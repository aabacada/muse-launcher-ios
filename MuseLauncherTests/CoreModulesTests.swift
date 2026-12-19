import XCTest
@testable import MuseLauncher

final class CoreModulesTests: XCTestCase {

    func testAccountJsonCodecRoundTripAndResilience() {
        let accounts = [
            Account(id: 1, name: "Work", avatar: "W", hasImage: true, shortcutToken: "tok1", proxy: "http://127.0.0.1:7890", tags: ["work", "jp"]),
            Account(id: 2, name: "Personal", avatar: "p", hasImage: false, shortcutToken: nil, proxy: "", tags: [])
        ]
        let json = AccountJsonCodec.toJson(accounts)
        XCTAssertNotNil(json)
        let decoded = AccountJsonCodec.fromJsonOrNull(json)
        XCTAssertEqual(decoded?.count, 2)
        XCTAssertEqual(decoded?[0].name, "Work")
        XCTAssertEqual(decoded?[0].shortcutToken, "tok1")
        XCTAssertEqual(decoded?[0].tags, ["work", "jp"])
        XCTAssertEqual(Account.dataStoreUUID(forAccountId: 1), Account.dataStoreUUID(forAccountId: 1))
        XCTAssertNotEqual(Account.dataStoreUUID(forAccountId: 1), Account.dataStoreUUID(forAccountId: 2))

        // Corrupted top-level JSON returns nil
        XCTAssertNil(AccountJsonCodec.fromJsonOrNull("{bad"))
        // Corrupted single entry skipped while valid entry kept
        let partial = AccountJsonCodec.fromJsonOrNull("[{\"id\":1,\"name\":\"OK\"},{\"oops\":true}]")
        XCTAssertEqual(partial?.count, 1)
    }

    func testAccountsStoreBackupRecoveryAndImport() {
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)
        XCTAssertEqual(store.accounts.count, 1)
        _ = store.addAccount(name: "Second", proxy: "socks5://127.0.0.1:1080", tags: ["ai"])
        XCTAssertEqual(store.accounts.count, 2)
        XCTAssertEqual(store.filteredAccounts(query: "ai").count, 1)

        // Corrupt current list -> recovers from list_prev
        kv.set("not-json", forKey: "accounts.list")
        let recovered = AccountsStore(store: kv, useKeychain: false)
        XCTAssertEqual(recovered.takeLoadNotice(), .recoveredFromBackup)
        XCTAssertFalse(recovered.accounts.isEmpty)

        // Backup strips credentials by default
        let a = Account(id: 10, name: "Cred", proxy: "http://user:pass@1.2.3.4:8080")
        let strippedJson = AccountBackup.exportJson([a], includeCredentials: false)
        XCTAssertFalse(strippedJson?.contains("user:pass") ?? true)
        XCTAssertTrue(strippedJson?.contains("1.2.3.4:8080") ?? false)

        let fullJson = AccountBackup.exportJson([a], includeCredentials: true)
        XCTAssertTrue(fullJson?.contains("user:pass@1.2.3.4:8080") ?? false)
    }

    func testProxyHelperAndProbe() {
        XCTAssertEqual(ProxyHelper.normalize("127.0.0.1:7890"), "http://127.0.0.1:7890")
        XCTAssertEqual(ProxyHelper.sanitizeForLog("http://u:p@1.2.3.4:3129"), "http://1.2.3.4:3129")
        XCTAssertEqual(ProxyHelper.sanitizeForLog(""), "(direct)")

        let parsed = ProxyHelper.parse("socks5://alice:secret@127.0.0.1:1080")
        XCTAssertEqual(parsed?.scheme, .socks5)
        XCTAssertEqual(parsed?.host, "127.0.0.1")
        XCTAssertEqual(parsed?.port, 1080)
        XCTAssertEqual(parsed?.username, "alice")
        XCTAssertEqual(parsed?.password, "secret")

        XCTAssertTrue(ProxyProbe.isHttpResponse(Data("HTTP/1.1 200 OK".utf8)))
        XCTAssertFalse(ProxyProbe.isHttpResponse(Data([0x05, 0x00])))
        XCTAssertTrue(ProxyProbe.isSocks5Reply(Data([0x05, 0x00])))
        XCTAssertEqual(ProxyProbe.proxyUrlFor(port: 7890, protocolName: ProxyProbe.protocolSOCKS5), "socks5://127.0.0.1:7890")
    }

    func testExitIpThemeLocaleUrlAndUpdater() {
        let info = ExitIpInfo.parse("{\"success\":true,\"ip\":\"1.2.3.4\",\"country\":\"Japan\"}")
        XCTAssertEqual(info?.display, "1.2.3.4 (Japan)")
        XCTAssertNil(ExitIpInfo.parse("{\"status\":\"fail\"}"))

        let header = ThemeCookieHelper.buildThemeCookieHeader(existingCookies: "theme=%7B%22accent%22%3A%22blue%22%7D", dark: true)
        XCTAssertTrue(header.contains("Domain=.muse.ai"))
        XCTAssertTrue(header.contains("dark"))

        XCTAssertEqual(LocaleHelper.resolveEffectiveLanguage(pref: "system", systemLanguageTag: "zh-Hans-CN"), "zh")
        XCTAssertEqual(LocaleHelper.resolveEffectiveLanguage(pref: "system", systemLanguageTag: "en-US"), "en")
        XCTAssertEqual(LocaleHelper.resolveEffectiveLanguage(pref: "zh", systemLanguageTag: "en-US"), "zh")

        XCTAssertTrue(MuseUrlHelper.isMusePage("https://muse.ai/chat/123"))
        XCTAssertTrue(MuseUrlHelper.isExternalPage("https://example.com"))
        XCTAssertTrue(MuseUrlHelper.isTrustedWebPermissionOrigin("https://foo.metaaiusercontent.com/app"))
        XCTAssertEqual(MuseUrlHelper.findLastMuseHistoryStep(["https://muse.ai/", "https://example.com", "https://example.org"], currentIndex: 2), -2)

        XCTAssertTrue(AppUpdateHelper.isNewerVersion(remote: "v1.10.0", current: "1.9.9"))
        XCTAssertFalse(AppUpdateHelper.isNewerVersion(remote: "v1.0.0", current: "1.0.0"))
        let rel = AppUpdateHelper.parseReleaseJSON("{\"tag_name\":\"v1.2.0\",\"name\":\"v1.2.0\",\"body\":\"## Notes\\n- Fix\",\"assets\":[{\"name\":\"MuseLauncher-v1.2.0-unsigned.ipa\",\"browser_download_url\":\"https://example.com/a.ipa\",\"size\":1024}]}")
        XCTAssertEqual(rel?.versionName, "1.2.0")
        XCTAssertEqual(rel?.ipaName, "MuseLauncher-v1.2.0-unsigned.ipa")
        XCTAssertNotNil(rel?.trollStoreInstallURL)
    }

    func testLruRegistryAndResourcePolicy() {
        let lru = LruAccountRegistry<String>(maxAlive: 2)
        XCTAssertTrue(lru.touchAndEvict(1, "a").isEmpty)
        XCTAssertTrue(lru.touchAndEvict(2, "b").isEmpty)
        _ = lru.get(1)
        let evicted = lru.touchAndEvict(3, "c")
        XCTAssertEqual(evicted, [2])
        XCTAssertEqual(ResourcePolicy.recommendedWebViewCapacity(totalMemoryBytes: 4 * ResourcePolicy.gb, lowPowerOrLowMemory: false), 2)
        XCTAssertEqual(ResourcePolicy.recommendedWebViewCapacity(totalMemoryBytes: 8 * ResourcePolicy.gb, lowPowerOrLowMemory: false), 3)
    }
}
