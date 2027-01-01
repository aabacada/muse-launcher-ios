import WebKit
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
        XCTAssertEqual(ProxyHelper.normalize("127.0.0.1:7890"), "mixed://127.0.0.1:7890")
        XCTAssertEqual(ProxyHelper.normalize("127.0.0.1:1999"), "mixed://127.0.0.1:1999")
        XCTAssertEqual(ProxyHelper.normalize("http://127.0.0.1:7890"), "http://127.0.0.1:7890")
        XCTAssertEqual(ProxyHelper.sanitizeForLog("http://u:p@1.2.3.4:3129"), "http://1.2.3.4:3129")
        XCTAssertEqual(ProxyHelper.sanitizeForLog("mixed://u:p@192.168.1.10:7890"), "mixed://192.168.1.10:7890")
        XCTAssertEqual(ProxyHelper.sanitizeForLog(""), "(direct)")

        let bareMixed = ProxyHelper.parse("127.0.0.1:1999")
        XCTAssertEqual(bareMixed?.scheme, .mixed)
        XCTAssertEqual(bareMixed?.host, "127.0.0.1")
        XCTAssertEqual(bareMixed?.port, 1999)

        let lanMixed = ProxyHelper.parse("mixed://alice:secret@192.168.1.10:7890")
        XCTAssertEqual(lanMixed?.scheme, .mixed)
        XCTAssertEqual(lanMixed?.host, "192.168.1.10")
        XCTAssertEqual(lanMixed?.port, 7890)
        XCTAssertEqual(lanMixed?.username, "alice")
        XCTAssertEqual(lanMixed?.password, "secret")

        let ipv6Mixed = ProxyHelper.parse("[::1]:1999")
        XCTAssertEqual(ipv6Mixed?.scheme, .mixed)
        XCTAssertEqual(ipv6Mixed?.host, "::1")
        XCTAssertEqual(ipv6Mixed?.port, 1999)
        XCTAssertEqual(ipv6Mixed?.normalizedURL, "mixed://[::1]:1999")

        XCTAssertEqual(ProxyHelper.makeProxyConfigurations(from: "127.0.0.1:1999").count, 2)
        XCTAssertEqual(ProxyHelper.makeProxyConfigurations(from: "socks5://127.0.0.1:1080").count, 1)

        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("127.0.0.1"))
        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("localhost"))
        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("192.168.1.10"))
        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("10.0.0.5"))
        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("172.16.0.2"))
        XCTAssertTrue(ProxyHelper.isLocalOrLANHost("mac.local"))
        XCTAssertFalse(ProxyHelper.isLocalOrLANHost("8.8.8.8"))
        XCTAssertFalse(ProxyHelper.isLocalOrLANHost("example.com"))

        XCTAssertEqual(ProxyHelper.replacingScheme("127.0.0.1:1999", with: .socks5), "socks5://127.0.0.1:1999")
        XCTAssertEqual(ProxyHelper.updatingCredentials("mixed://192.168.1.10:7890", username: "u", password: "p"), "mixed://u:p@192.168.1.10:7890")
        XCTAssertEqual(AccountBackup.stripProxyCredentials("mixed://u:p@192.168.1.10:7890"), "mixed://192.168.1.10:7890")

        let parsed = ProxyHelper.parse("socks5://alice:secret@127.0.0.1:1080")
        XCTAssertEqual(parsed?.scheme, .socks5)
        XCTAssertEqual(parsed?.host, "127.0.0.1")
        XCTAssertEqual(parsed?.port, 1080)
        XCTAssertEqual(parsed?.username, "alice")
        XCTAssertEqual(parsed?.password, "secret")

        XCTAssertTrue(ProxyProbe.isHttpResponse(Data("HTTP/1.1 200 OK".utf8)))
        XCTAssertFalse(ProxyProbe.isHttpResponse(Data([0x05, 0x00])))
        XCTAssertTrue(ProxyProbe.isSocks5Reply(Data([0x05, 0x00])))
        XCTAssertEqual(ProxyProbe.protocolLabel("mixed://127.0.0.1:1999"), "MIXED")
        XCTAssertEqual(ProxyProbe.proxyUrlFor(port: 1999, protocolName: ProxyProbe.protocolMixed), "mixed://127.0.0.1:1999")
        XCTAssertEqual(ProxyProbe.proxyUrlFor(port: 7890, protocolName: ProxyProbe.protocolSOCKS5), "socks5://127.0.0.1:7890")
        XCTAssertTrue(ProxyProbe.defaultScanPorts.contains(1999))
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

    func testTunnelNodeParsersAndFailClosedConfig() {
        // VLESS Reality + Vision
        let vlessURI = "vless://11111111-1111-1111-1111-111111111111@jp.example.com:443?encryption=none&security=reality&sni=www.microsoft.com&fp=chrome&pbk=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&sid=0123abcd&flow=xtls-rprx-vision&type=tcp#JP-Node"
        XCTAssertTrue(ProxyNodeParser.isTunnelProxy(vlessURI))
        XCTAssertTrue(KeychainProxyCrypto.hasCredentials(vlessURI))
        if case .success(let node) = ProxyNodeParser.parse(vlessURI) {
            XCTAssertEqual(node.kind, .vless)
            XCTAssertEqual(node.server, "jp.example.com")
            XCTAssertEqual(node.port, 443)
            XCTAssertTrue(node.displaySummary.contains("VLESS"))
            XCTAssertTrue(node.displaySummary.contains("Reality"))
            XCTAssertEqual(node.outboundDict["flow"] as? String, "xtls-rprx-vision")
        } else {
            XCTFail("Failed to parse VLESS Reality URI")
        }

        // AnyTLS
        let anytlsURI = "anytls://secret-pass@any.example.com:8443?sni=any.example.com&fp=firefox&idle_session_check_interval=30s&idle_session_timeout=30s&min_idle_session=2#SG-AnyTLS"
        if case .success(let node) = ProxyNodeParser.parse(anytlsURI) {
            XCTAssertEqual(node.kind, .anytls)
            XCTAssertEqual(node.outboundDict["type"] as? String, "anytls")
            XCTAssertEqual(node.outboundDict["password"] as? String, "secret-pass")
            XCTAssertEqual(node.outboundDict["min_idle_session"] as? Int, 2)
        } else {
            XCTFail("Failed to parse AnyTLS URI")
        }

        // Trojan gRPC
        let trojanURI = "trojan://tr-pass@tr.example.com:443?sni=tr.example.com&type=grpc&serviceName=svc#US-Trojan"
        if case .success(let node) = ProxyNodeParser.parse(trojanURI) {
            XCTAssertEqual(node.kind, .trojan)
            XCTAssertEqual(node.transportSummary, "grpc")
        } else {
            XCTFail("Failed to parse Trojan URI")
        }

        // Backup redaction strips secrets from tunnel URIs
        let redacted = AccountBackup.stripProxyCredentials(vlessURI)
        XCTAssertFalse(redacted.contains("11111111-1111-1111-1111-111111111111"))
        XCTAssertFalse(redacted.contains("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"))
        XCTAssertFalse(redacted.contains("0123abcd"))

        // Shadowsocks SIP002
        let ssCred = Data("aes-256-gcm:my-ss-pass".utf8).base64EncodedString()
        let ssURI = "ss://\(ssCred)@ss.example.com:8388#SS"
        if case .success(let ssNode) = ProxyNodeParser.parse(ssURI) {
            XCTAssertEqual(ssNode.kind, .shadowsocks)
            XCTAssertEqual(ssNode.outboundDict["method"] as? String, "aes-256-gcm")
        } else {
            XCTFail("Failed to parse SS URI")
        }

        // VMess JSON
        let vmessPayload = Data("{\"add\":\"vm.example.com\",\"port\":\"443\",\"id\":\"33333333-3333-3333-3333-333333333333\",\"aid\":0,\"net\":\"ws\",\"path\":\"/vm\",\"tls\":\"tls\",\"sni\":\"vm.example.com\",\"ps\":\"VM\"}".utf8).base64EncodedString()
        if case .success(let vmNode) = ProxyNodeParser.parse("vmess://\(vmessPayload)") {
            XCTAssertEqual(vmNode.kind, .vmess)
            XCTAssertEqual(vmNode.server, "vm.example.com")
        } else {
            XCTFail("Failed to parse VMess URI")
        }

        // Hysteria2 & TUIC
        if case .success(let hyNode) = ProxyNodeParser.parse("hy2://hy-pass@hy.example.com:443?sni=hy.example.com&obfs=salamander&obfs-password=op#HY2") {
            XCTAssertEqual(hyNode.kind, .hysteria2)
        } else {
            XCTFail("Failed to parse Hysteria2 URI")
        }
        if case .success(let tuicNode) = ProxyNodeParser.parse("tuic://44444444-4444-4444-4444-444444444444:tp@tuic.example.com:443?sni=tuic.example.com&congestion_control=bbr#TUIC") {
            XCTAssertEqual(tuicNode.kind, .tuic)
        } else {
            XCTFail("Failed to parse TUIC URI")
        }

        // Raw JSON & real sing-box core validation in Simulator
        let rawJSON = "{\"type\":\"anytls\",\"server\":\"any.example.com\",\"server_port\":443,\"password\":\"pw\",\"tls\":{\"enabled\":true,\"server_name\":\"any.example.com\"}}"
        guard case .success(let vlessNode) = ProxyNodeParser.parse(vlessURI),
              case .success(let anyNode) = ProxyNodeParser.parse(rawJSON) else {
            return XCTFail("Failed to parse nodes for config generation")
        }
        guard let cfg = ProxyNodeParser.buildMultiAccountSingBoxConfig(
            listenPort: 18088,
            sessionSecret: "unit-test-secret",
            accountOutbounds: [(1, vlessNode.outboundDict), (2, anyNode.outboundDict)]
        ) else {
            return XCTFail("Failed to build multi-account sing-box config")
        }
        XCTAssertTrue(cfg.contains("\"action\":\"reject\""))
        XCTAssertFalse(cfg.contains("\"type\":\"direct\""))

        if EmbeddedProxyRuntime.shared.isCoreLinked {
            XCTAssertNil(EmbeddedProxyRuntime.shared.validateConfig(cfg), "sing-box core rejected generated config")
        }
    }

    func testShadowrocketVLESSAndSIP003TrojanAndSubscriptions() {
        // Screenshot 1 style: Shadowrocket Base64 vless:// with double-encoded path + ed=2048
        let inner = "auto:474b1c2e-3f4a-4574-8b2f-112233445566@cf.example.com:443"
        let b64 = Data(inner.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let srVLESS = "vless://\(b64)?path=%252F%253Fed%253D2048&obfs=websocket&tls=1&peer=cf.example.com&remarks=%E7%BE%8E%E5%9B%BD"
        guard case .success(let vlessNode) = ProxyNodeParser.parse(srVLESS) else {
            return XCTFail("Failed to parse Shadowrocket Base64 vless://")
        }
        XCTAssertEqual(vlessNode.kind, .vless)
        XCTAssertEqual(vlessNode.server, "cf.example.com")
        XCTAssertEqual(vlessNode.port, 443)
        XCTAssertEqual(vlessNode.transportSummary, "ws")
        XCTAssertEqual(vlessNode.remark, "美国")
        let ws = vlessNode.outboundDict["transport"] as? [String: Any]
        XCTAssertEqual(ws?["type"] as? String, "ws")
        XCTAssertEqual(ws?["path"] as? String, "/")
        XCTAssertEqual(ws?["max_early_data"] as? Int, 2048)
        XCTAssertEqual(ws?["early_data_header_name"] as? String, "Sec-WebSocket-Protocol")

        // Screenshot 2 style: trojan:// with SIP003 plugin=obfs-local;obfs=websocket;obfs-host=...;obfs-uri=/ws
        let trPluginURI = "trojan://pass123@fhl-direct-us.onrender.com:443?plugin=obfs-local;obfs%3Dwebsocket;obfs-host%3Dfhl-direct-us.onrender.com;obfs-uri%3D/ws#Render%E7%9B%B4%E5%87%BA-%E7%BE%8E%E5%9B%BD"
        guard case .success(let trNode) = ProxyNodeParser.parse(trPluginURI) else {
            return XCTFail("Failed to parse SIP003 trojan://")
        }
        XCTAssertEqual(trNode.kind, .trojan)
        XCTAssertEqual(trNode.transportSummary, "ws")
        let trWS = trNode.outboundDict["transport"] as? [String: Any]
        XCTAssertEqual(trWS?["type"] as? String, "ws")
        XCTAssertEqual(trWS?["path"] as? String, "/ws")
        XCTAssertEqual((trWS?["headers"] as? [String: String])?["Host"], "fhl-direct-us.onrender.com")

        if EmbeddedProxyRuntime.shared.isCoreLinked {
            if let cfg = ProxyNodeParser.buildMultiAccountSingBoxConfig(
                listenPort: 18090,
                sessionSecret: "sr-test",
                accountOutbounds: [(1, vlessNode.outboundDict), (2, trNode.outboundDict)]
            ) {
                XCTAssertNil(EmbeddedProxyRuntime.shared.validateConfig(cfg))
            }
        }

        // Subscription parser: Base64 URI list
        let subRaw = Data("\(srVLESS)\n\(trPluginURI)\n".utf8).base64EncodedString()
        let b64Nodes = SubscriptionParser.parseNodes(from: subRaw)
        XCTAssertEqual(b64Nodes.count, 2)

        // Subscription parser: Clash YAML flow + block entries
        let yaml = """
        proxies:
          - {name: "US-Flow", type: trojan, server: us.example.com, port: 443, password: pw, network: ws, ws-opts: {path: /ws}}
          - name: JP-Block
            type: anytls
            server: jp.example.com
            port: 443
            password: pw2
            sni: jp.example.com
        """
        let yamlNodes = SubscriptionParser.parseNodes(from: yaml)
        XCTAssertEqual(yamlNodes.count, 2)
        XCTAssertEqual(yamlNodes[0].protocolLabel, "TROJAN")
        XCTAssertEqual(yamlNodes[1].protocolLabel, "ANYTLS")

        // Subscription parser: sing-box JSON
        let sbJSON = "{\"outbounds\":[{\"type\":\"direct\",\"tag\":\"direct\"},{\"type\":\"anytls\",\"tag\":\"SG\",\"server\":\"sg.example.com\",\"server_port\":443,\"password\":\"p\",\"tls\":{\"enabled\":true,\"server_name\":\"sg.example.com\"}}]}"
        let sbNodes = SubscriptionParser.parseNodes(from: sbJSON)
        XCTAssertEqual(sbNodes.count, 1)
        XCTAssertEqual(sbNodes[0].name, "SG")
    }

    func testMultiSiteURLsAndStartupSettingsAndAntigravityHans() {
        // URL normalization & site classification
        XCTAssertEqual(MuseUrlHelper.normalizeUserInputURL("x.com"), "https://x.com/")
        XCTAssertEqual(MuseUrlHelper.normalizeUserInputURL("https://antigravity.google.com"), "https://antigravity.google.com/")
        XCTAssertNil(MuseUrlHelper.normalizeUserInputURL("   "))
        XCTAssertNil(MuseUrlHelper.normalizeUserInputURL("not a url"))
        XCTAssertTrue(MuseUrlHelper.isXPage("https://x.com/home"))
        XCTAssertTrue(MuseUrlHelper.isXPage("https://twitter.com/i/flow/login"))
        XCTAssertTrue(MuseUrlHelper.isAntigravityPage("https://antigravity.google.com/"))
        XCTAssertTrue(MuseUrlHelper.isAntigravityPage("https://sub.antigravity.google.com/app"))
        XCTAssertFalse(MuseUrlHelper.isAntigravityPage("https://accounts.google.com/signin"))
        XCTAssertTrue(MuseUrlHelper.isSameSite("https://twitter.com/foo", as: "https://x.com/"))
        XCTAssertTrue(MuseUrlHelper.isExternalPage("https://example.org", homeURL: "https://x.com/"))
        XCTAssertFalse(MuseUrlHelper.isExternalPage("https://x.com/explore", homeURL: "https://x.com/"))
        XCTAssertEqual(
            MuseUrlHelper.findLastHomeHistoryStep(["https://x.com/home", "https://example.com", "https://example.org"], currentIndex: 2, homeURL: "https://x.com/"),
            -2
        )

        // Account homeURL JSON round-trip & legacy compatibility
        let legacyDecoded = AccountJsonCodec.fromJsonOrNull("[{\"id\":1,\"name\":\"Old\"}]")
        XCTAssertEqual(legacyDecoded?.first?.homeURL, MuseUrlHelper.startURL)

        let multi = [
            Account(id: 1, name: "M", homeURL: "https://muse.ai/"),
            Account(id: 2, name: "X1", avatar: "X", homeURL: "https://x.com/")
        ]
        let multiJson = AccountJsonCodec.toJson(multi)
        let multiDecoded = AccountJsonCodec.fromJsonOrNull(multiJson)
        XCTAssertEqual(multiDecoded?[1].homeURL, "https://x.com/")
        let exported = AccountBackup.exportJson(multi, includeCredentials: false)
        XCTAssertTrue(exported?.contains("https://x.com/") ?? false)
        XCTAssertEqual(AccountJsonCodec.fromJsonOrNull(exported)?[1].homeURL, "https://x.com/")

        // Store startup mode cleanup & search by homeURL & Antigravity settings
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)
        let xAcct = store.addAccount(name: "My X", avatar: "X", homeURL: "x.com")
        XCTAssertEqual(xAcct.homeURL, "https://x.com/")
        XCTAssertEqual(store.filteredAccounts(query: "x.com").count, 1)

        store.startupMode = AccountsStore.startupModeFixedAccount
        store.startupAccountId = xAcct.id
        XCTAssertEqual(store.startupMode, AccountsStore.startupModeFixedAccount)
        XCTAssertEqual(store.startupAccountId, xAcct.id)
        store.deleteAccount(id: xAcct.id)
        XCTAssertEqual(store.startupAccountId, 0)
        XCTAssertEqual(store.startupMode, AccountsStore.startupModeLastUsed)

        XCTAssertTrue(store.antigravityHansEnabled)
        XCTAssertFalse(store.antigravityKeepEnglishLabels)
        store.antigravityHansEnabled = false
        store.antigravityKeepEnglishLabels = true
        XCTAssertFalse(store.antigravityHansEnabled)
        XCTAssertTrue(store.antigravityKeepEnglishLabels)

        // Antigravity-Hans helper checks
        let dummyOverlay = String(repeating: " ", count: 60_000) + "app-2.42.0-20261219-r3 __antigravityZhPatchInstalled __antigravityZhSetLang"
        XCTAssertTrue(AntigravityHansHelper.isValidOverlayScript(dummyOverlay))
        XCTAssertFalse(AntigravityHansHelper.isValidOverlayScript("short"))
        XCTAssertEqual(AntigravityHansHelper.extractFingerprint(from: dummyOverlay), "app-2.42.0-20261219-r3")
        XCTAssertTrue(AntigravityHansHelper.buildHideDesktopUIScript().contains("data-agy-hans-ui"))
        let syncJS = AntigravityHansHelper.buildSyncPreferencesScript(enabled: true, keepEnglishLabels: true)
        XCTAssertTrue(syncJS.contains("antigravityHansLang', 'zh'"))
        XCTAssertTrue(syncJS.contains("antigravityHansEnglishLabels', '1'"))
    }

    func testBookmarksExternalJumpFeedbackIconAndAppLock() {
        // Global Bookmarks Store
        let bmKV = InMemoryKeyValueStore()
        let bmStore = BookmarksStore(store: bmKV)
        XCTAssertTrue(bmStore.bookmarks.isEmpty)
        XCTAssertNil(bmStore.add(title: "Bad", url: "not a url"))
        let b1 = bmStore.add(title: "X Home", url: "x.com")
        XCTAssertNotNil(b1)
        XCTAssertEqual(b1?.url, "https://x.com/")
        XCTAssertTrue(bmStore.containsURL("https://x.com/"))
        // Duplicate URL updates title instead of adding duplicate row
        let b1Updated = bmStore.add(title: "Twitter / X", url: "https://x.com/")
        XCTAssertEqual(bmStore.bookmarks.count, 1)
        XCTAssertEqual(b1Updated?.title, "Twitter / X")
        let b2 = bmStore.add(title: "AG", url: "https://antigravity.google.com/")
        XCTAssertEqual(bmStore.bookmarks.count, 2)
        // Reorder & persist
        bmStore.move(fromOffsets: IndexSet(integer: 0), toOffset: 2)
        let reloaded = BookmarksStore(store: bmKV)
        XCTAssertEqual(reloaded.bookmarks.count, 2)
        XCTAssertEqual(reloaded.bookmarks.last?.id, b2?.id)
        if let b1Id = b1?.id {
            reloaded.delete(id: b1Id)
            XCTAssertEqual(reloaded.bookmarks.count, 1)
        }

        // External app redirect detection
        XCTAssertTrue(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "twitter://timeline")))
        XCTAssertTrue(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "x://home")))
        XCTAssertTrue(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "itms-apps://apps.apple.com/app/id333903271")))
        XCTAssertTrue(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "https://apps.apple.com/us/app/x/id333903271")))
        XCTAssertFalse(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "https://x.com/home")))
        XCTAssertFalse(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "https://muse.ai/")))
        XCTAssertFalse(MuseUrlHelper.shouldPromptExternalAppLaunch(URL(string: "about:blank")))
        XCTAssertEqual(MuseUrlHelper.externalLaunchKey(for: URL(string: "twitter://timeline")!), "x-app")
        XCTAssertEqual(MuseUrlHelper.externalLaunchKey(for: URL(string: "x://home")!), "x-app")
        XCTAssertEqual(MuseUrlHelper.externalLaunchKey(for: URL(string: "https://apps.apple.com/app/id1")!), "appstore")
        XCTAssertEqual(MuseUrlHelper.externalAppDisplayName(for: URL(string: "twitter://post")!, chinese: true), "X (Twitter)")
        XCTAssertEqual(MuseUrlHelper.externalAppDisplayName(for: URL(string: "https://apps.apple.com/app/id1")!, chinese: true), "App Store")

        // Antigravity icon font guard & web feedback modal translations
        let iconGuard = AntigravityHansHelper.buildIconFontGuardScript()
        XCTAssertTrue(iconGuard.contains("material-symbols"))
        XCTAssertTrue(iconGuard.contains("google-symbols"))
        XCTAssertTrue(iconGuard.contains("getComputedStyle"))
        let patched = AntigravityHansHelper.patchOverlayForWeb("function shouldSkipSubtree(node) {\n  return false;\n}")
        XCTAssertTrue(patched.contains("__webmultiIsIconFontNode"))
        let webExtras = AntigravityHansHelper.buildWebCustomTranslationsScript()
        XCTAssertTrue(webExtras.contains("What's the issue?"))
        XCTAssertTrue(webExtras.contains("发送反馈"))

        // WebRTC block shim & default setting
        let rtcScript = WebViewBridgeShims.webRTCBlockScript()
        XCTAssertTrue(rtcScript.contains("RTCPeerConnection"))
        XCTAssertTrue(rtcScript.contains("webkitRTCPeerConnection"))
        XCTAssertTrue(rtcScript.contains("HTMLIFrameElement"))
        let rtcKV = InMemoryKeyValueStore()
        let rtcStore = AccountsStore(store: rtcKV, useKeychain: false)
        XCTAssertTrue(rtcStore.blockWebRTC)
        rtcStore.blockWebRTC = false
        XCTAssertFalse(rtcStore.blockWebRTC)

        // Embedded proxy loopback health probe & reactivation guard
        XCTAssertFalse(EmbeddedProxyRuntime.shared.isLoopbackPortReachable(9, timeoutMs: 100))
        XCTAssertEqual(EmbeddedProxyRuntime.shared.reactivateIfNeeded(accounts: []), .notNeeded)

        // App Lock Manager (salted SHA-256 + hint + verify + change + disable)
        let lockKV = InMemoryKeyValueStore()
        let lock = AppLockManager(store: lockKV, useKeychain: false)
        XCTAssertFalse(lock.isEnabled)
        XCTAssertFalse(lock.verify("1234"))
        XCTAssertTrue(lock.setPassword("secret123", hint: "常用暗号"))
        XCTAssertTrue(lock.isEnabled)
        XCTAssertEqual(lock.passwordHint, "常用暗号")
        XCTAssertTrue(lock.verify("secret123"))
        XCTAssertFalse(lock.verify("wrong"))
        // Persistence across re-init
        let lockReloaded = AppLockManager(store: lockKV, useKeychain: false)
        XCTAssertTrue(lockReloaded.isEnabled)
        XCTAssertTrue(lockReloaded.verify("secret123"))
        // Change password rejects wrong old, accepts right old
        XCTAssertFalse(lockReloaded.changePassword(oldPassword: "bad", newPassword: "newpw", hint: "h2"))
        XCTAssertTrue(lockReloaded.changePassword(oldPassword: "secret123", newPassword: "newpw", hint: "新提示"))
        XCTAssertEqual(lockReloaded.passwordHint, "新提示")
        XCTAssertFalse(lockReloaded.verify("secret123"))
        XCTAssertTrue(lockReloaded.verify("newpw"))
        // Disable rejects wrong old, clears on right old
        XCTAssertFalse(lockReloaded.disable(oldPassword: "secret123"))
        XCTAssertTrue(lockReloaded.disable(oldPassword: "newpw"))
        XCTAssertFalse(lockReloaded.isEnabled)
        XCTAssertEqual(lockReloaded.passwordHint, "")
    }

    func testGitHubChineseXSwipeBackAndNotificationDot() {
        // GitHub URL classification & preset
        XCTAssertTrue(MuseUrlHelper.isGitHubPage("https://github.com/setube/github-chinese"))
        XCTAssertTrue(MuseUrlHelper.isGitHubPage("https://gist.github.com/"))
        XCTAssertFalse(MuseUrlHelper.isGitHubPage("https://raw.githubusercontent.com/a/b/main/c"))
        XCTAssertEqual(MuseUrlHelper.shortSiteLabel(for: "https://github.com/foo/bar"), "github.com")
        XCTAssertEqual(MuseUrlHelper.defaultAvatar(for: "https://github.com/"), "GH")
        XCTAssertEqual(MuseUrlHelper.defaultNamePrefix(for: "https://github.com/"), "GitHub")
        XCTAssertTrue(MuseUrlHelper.isSameSite("https://github.com/a/b", as: "https://github.com/"))
        XCTAssertTrue(MuseUrlHelper.SitePreset.presets.contains(where: { $0.id == "github" }))

        // Store settings defaults & persistence
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)
        XCTAssertTrue(store.githubHansEnabled)
        XCTAssertTrue(store.xSwipeBackEnabled)
        store.githubHansEnabled = false
        store.xSwipeBackEnabled = false
        let reloaded = AccountsStore(store: kv, useKeychain: false)
        XCTAssertFalse(reloaded.githubHansEnabled)
        XCTAssertFalse(reloaded.xSwipeBackEnabled)

        // Helpers sync scripts
        XCTAssertTrue(GitHubChineseHelper.buildSyncScript(enabled: true).contains("__webmultiGitHubSetLang"))
        XCTAssertTrue(GitHubChineseHelper.buildSyncScript(enabled: false).contains("'en'"))
        XCTAssertTrue(XSwipeBackHelper.buildSyncScript(enabled: true).contains("__webmultiXSwipeBackEnabled = true"))
        XCTAssertTrue(XSwipeBackHelper.buildSyncScript(enabled: false).contains("__webmultiXSwipeBackEnabled = false"))

        // Notification title unread counter & site DOM probe selection
        XCTAssertEqual(NotificationProbeHelper.extractTitleUnreadCount("(3) Home / X"), 3)
        XCTAssertEqual(NotificationProbeHelper.extractTitleUnreadCount("[2] Notifications"), 2)
        XCTAssertEqual(NotificationProbeHelper.extractTitleUnreadCount("（1）新消息"), 1)
        XCTAssertEqual(NotificationProbeHelper.extractTitleUnreadCount("• Muse"), 1)
        XCTAssertEqual(NotificationProbeHelper.extractTitleUnreadCount("GitHub"), 0)
        XCTAssertNotNil(NotificationProbeHelper.buildDomBadgeProbeScript(for: "https://x.com/home"))
        XCTAssertNotNil(NotificationProbeHelper.buildDomBadgeProbeScript(for: "https://github.com/"))
        XCTAssertNotNil(NotificationProbeHelper.buildDomBadgeProbeScript(for: "https://antigravity.google.com/"))
        XCTAssertNil(NotificationProbeHelper.buildDomBadgeProbeScript(for: "https://muse.ai/"))

        // Bridge shim includes MuseNotify & Notification hook
        let shim = WebViewBridgeShims.accountBridgeShimScript(navigatorLanguage: "zh-CN")
        XCTAssertTrue(shim.contains("MuseNotify"))
        XCTAssertTrue(shim.contains("WrappedNotification"))
    }

    func testWebViewKeyboardGuardClampsFixedViewportOnly() {
        let fixedWebView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        WebViewKeyboardHelper.configure(fixedWebView)

        XCTAssertEqual(fixedWebView.scrollView.contentInsetAdjustmentBehavior, .never)
        XCTAssertTrue(NSStringFromClass(type(of: fixedWebView.scrollView)).hasSuffix("_KeyboardGuard"))

        fixedWebView.scrollView.contentSize = CGSize(width: 390, height: 800)
        fixedWebView.scrollView.setContentOffset(CGPoint(x: 0, y: 300), animated: false)
        XCTAssertEqual(fixedWebView.scrollView.contentOffset.y, 0)

        fixedWebView.scrollView.setContentOffset(CGPoint(x: 0, y: 240), animated: true)
        XCTAssertEqual(fixedWebView.scrollView.contentOffset.y, 0)

        WebViewKeyboardHelper.lockTransition(for: fixedWebView.scrollView, duration: 0.5)
        fixedWebView.frame = CGRect(x: 0, y: 0, width: 390, height: 464)
        fixedWebView.scrollView.setContentOffset(CGPoint(x: 0, y: 250), animated: false)
        XCTAssertEqual(fixedWebView.scrollView.contentOffset.y, 0)

        let scrollableWebView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        WebViewKeyboardHelper.configure(scrollableWebView)
        scrollableWebView.scrollView.contentSize = CGSize(width: 390, height: 2400)
        scrollableWebView.scrollView.setContentOffset(CGPoint(x: 0, y: 300), animated: false)
        XCTAssertEqual(scrollableWebView.scrollView.contentOffset.y, 300)
    }

    func testAccountGroupsStoreCodecAndSafeDeletion() {
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)

        let aiGroup = store.addGroup(name: "AI 工具", icon: "🤖")
        let socialGroup = store.addGroup(name: "社交", icon: "")
        XCTAssertEqual(aiGroup.displayBadge, "🤖")
        XCTAssertEqual(socialGroup.displayBadge, "社交")

        let a1 = store.addAccount(name: "Muse Work", avatar: "M", homeURL: "https://muse.ai/", groupId: aiGroup.id)
        let a2 = store.addAccount(name: "X Main", avatar: "X", homeURL: "https://x.com/")
        store.assignAccount(id: a2.id, toGroupId: socialGroup.id)
        XCTAssertEqual(store.findById(a1.id)?.groupId, aiGroup.id)
        XCTAssertEqual(store.findById(a2.id)?.groupId, socialGroup.id)

        // JSON codec round-trip preserves group_id and keeps legacy entries without group_id as nil
        let encoded = AccountJsonCodec.toJson(store.accounts)
        XCTAssertNotNil(encoded)
        let decoded = AccountJsonCodec.fromJsonOrNull(encoded)
        XCTAssertEqual(decoded?.first(where: { $0.id == a1.id })?.groupId, aiGroup.id)
        XCTAssertEqual(decoded?.first(where: { $0.id == a2.id })?.groupId, socialGroup.id)

        let legacyJSON = #"[{"id":99,"name":"Legacy","avatar":"L","hasImage":false,"proxy":"","tags":[],"home_url":"https://muse.ai/"}]"#
        let legacyParsed = AccountJsonCodec.fromJsonOrNull(legacyJSON)
        XCTAssertEqual(legacyParsed?.count, 1)
        XCTAssertNil(legacyParsed?.first?.groupId)

        // Reload persistence check
        let reloaded = AccountsStore(store: kv, useKeychain: false)
        XCTAssertEqual(reloaded.groups.count, 2)
        XCTAssertEqual(reloaded.findById(a1.id)?.groupId, aiGroup.id)

        // Deleting a group preserves member accounts and ungroups them
        let countBefore = reloaded.accounts.count
        XCTAssertTrue(reloaded.deleteGroup(id: aiGroup.id))
        XCTAssertEqual(reloaded.accounts.count, countBefore)
        XCTAssertNotNil(reloaded.findById(a1.id))
        XCTAssertNil(reloaded.findById(a1.id)?.groupId)
        XCTAssertEqual(reloaded.findById(a2.id)?.groupId, socialGroup.id)
    }

    func testMicrosoftPageTranslateHelperAndBilingualSetting() throws {
        // HTML escape/decode round-trip matching OnlyTranslate microsoft.ts
        let sample = "AT&T <script> & \"quote\""
        let escaped = MicrosoftPageTranslateHelper.escapePlainText(sample)
        XCTAssertEqual(escaped, "AT&amp;T &lt;script&gt; &amp; \"quote\"")
        XCTAssertEqual(MicrosoftPageTranslateHelper.decodePlainText(escaped), sample)

        // Batch JSON response parsing
        let payload = """
        [
          {"detectedLanguage":{"language":"en","score":0.95},"translations":[{"text":"你好 &amp; 世界","to":"zh-Hans"}]},
          {"detectedLanguage":{"language":"en","score":0.90},"translations":[{"text":"&lt;打开菜单&gt;","to":"zh-Hans"}]}
        ]
        """
        let parsed = try MicrosoftPageTranslateHelper.parsePrimaryResponse(Data(payload.utf8), expectedCount: 2)
        XCTAssertEqual(parsed, ["你好 & 世界", "<打开菜单>"])

        // Target language mapping
        XCTAssertEqual(MicrosoftPageTranslateHelper.targetLanguage(for: LocaleHelper.langZh), "zh-Hans")
        XCTAssertEqual(MicrosoftPageTranslateHelper.targetLanguage(for: LocaleHelper.langEn), "en")

        // Bilingual mode setting default & persistence
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)
        XCTAssertFalse(store.pageTranslateBilingual)
        store.pageTranslateBilingual = true
        XCTAssertTrue(AccountsStore(store: kv, useKeychain: false).pageTranslateBilingual)

        // Bundled JS engine loads cleanly
        let script = MicrosoftPageTranslateHelper.loadPageTranslateScript()
        XCTAssertNotNil(script)
        XCTAssertTrue(script?.contains("__webmultiPageTranslate") == true)
        XCTAssertTrue(script?.contains("MuseTranslate") == true)
    }

    func testGitHubChineseFullBundleValidation() {
        let localeJS = GitHubChineseHelper.loadLocaleScript()
        XCTAssertNotNil(localeJS)
        XCTAssertTrue(GitHubChineseHelper.isValidLocaleBundle(localeJS ?? ""))

        let engineJS = GitHubChineseHelper.loadEngineScript()
        XCTAssertNotNil(engineJS)
        XCTAssertTrue(engineJS?.contains("__githubChineseLocales") == true)
        XCTAssertTrue(engineJS?.contains("__webmultiGitHubReinstall") == true)
        XCTAssertTrue(engineJS?.contains("\\u001f") == true)

        XCTAssertFalse(GitHubChineseHelper.isValidLocaleBundle("invalid"))
        XCTAssertEqual(GitHubChineseHelper.currentVersionLabel(), GitHubChineseHelper.bundledVersionLabel)

        let assets: [[String: Any]] = [
            ["name": "github-chinese-1.9.8-sources.zip", "browser_download_url": "https://example.com/sources.zip"],
            ["name": "github-chinese-1.9.8-edge.zip", "browser_download_url": "https://example.com/edge.zip"],
            ["name": "github-chinese-1.9.8-chrome.zip", "browser_download_url": "https://example.com/chrome.zip"]
        ]
        XCTAssertEqual(GitHubChineseHelper.pickReleaseZipAssetURL(from: assets), "https://example.com/chrome.zip")
    }

    func testDefaultThemePaletteTokens() {
        let light = ThemePalette.light
        let dark = ThemePalette.dark
        XCTAssertFalse(light.isDark)
        XCTAssertTrue(dark.isDark)
        XCTAssertFalse(light.usesGlassChrome)
        XCTAssertFalse(dark.usesGlassChrome)
        XCTAssertEqual(light.drawerInset, 0)
        XCTAssertEqual(dark.drawerInset, 0)
        XCTAssertEqual(light.drawerCornerRadius, 0)
        XCTAssertEqual(dark.drawerCornerRadius, 0)
        XCTAssertEqual(light.cardStrokeWidth, 1.0)
        XCTAssertEqual(dark.cardStrokeWidth, 1.0)
    }

    func testScopedAccountGroupingFilteringAndReordering() {
        let kv = InMemoryKeyValueStore()
        let store = AccountsStore(store: kv, useKeychain: false)
        let firstDefaultId = store.accounts[0].id // ungrouped default "Muse 1"

        let gAI = store.addGroup(name: "AI 矩阵", icon: "AI")
        let gSocial = store.addGroup(name: "日常社交", icon: "社")

        // Interleave accounts across groups and ungrouped
        let a1 = store.addAccount(name: "Muse Pro", avatar: "M", tags: ["主力"], homeURL: "https://muse.ai/", groupId: gAI.id)
        let s1 = store.addAccount(name: "X Feed", avatar: "X", tags: ["资讯"], homeURL: "https://x.com/", groupId: gSocial.id)
        let u2 = store.addAccount(name: "Work Mail", avatar: "W", homeURL: "https://mail.work.io/")
        let a2 = store.addAccount(name: "Antigravity Dev", avatar: "AG", tags: ["开发"], homeURL: "https://antigravity.google.com/", groupId: gAI.id)
        let a3 = store.addAccount(name: "Claude Lab", avatar: "C", tags: ["研究"], homeURL: "https://claude.ai/", groupId: gAI.id)

        // Partition check: grouped + ungrouped cover all accounts with zero overlap
        let aiIds = store.accounts(inGroupId: gAI.id).map(\.id)
        let socialIds = store.accounts(inGroupId: gSocial.id).map(\.id)
        let ungroupedIds = store.ungroupedAccounts().map(\.id)
        XCTAssertEqual(aiIds, [a1.id, a2.id, a3.id])
        XCTAssertEqual(socialIds, [s1.id])
        XCTAssertEqual(ungroupedIds, [firstDefaultId, u2.id])
        XCTAssertEqual(Set(aiIds).intersection(ungroupedIds).count, 0)
        XCTAssertEqual(Set(aiIds).intersection(socialIds).count, 0)

        // Search filters inside groups and ungrouped cleanly
        XCTAssertEqual(store.accounts(inGroupId: gAI.id, matching: "开发").map(\.id), [a2.id])
        XCTAssertEqual(store.accounts(inGroupId: gSocial.id, matching: "开发").count, 0)
        XCTAssertEqual(store.ungroupedAccounts(matching: "mail").map(\.id), [u2.id])

        // Scoped reorder inside gAI leaves gSocial & ungrouped slots intact
        store.reorderAccountWithinScope(id: a3.id, toPosition: .top)
        XCTAssertEqual(store.accounts(inGroupId: gAI.id).map(\.id), [a3.id, a1.id, a2.id])
        XCTAssertEqual(store.accounts(inGroupId: gSocial.id).map(\.id), [s1.id])
        XCTAssertEqual(store.ungroupedAccounts().map(\.id), [firstDefaultId, u2.id])

        store.reorderAccountWithinScope(id: a3.id, toPosition: .down)
        XCTAssertEqual(store.accounts(inGroupId: gAI.id).map(\.id), [a1.id, a3.id, a2.id])

        store.moveAccountsInScope(groupId: gAI.id, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.accounts(inGroupId: gAI.id).map(\.id), [a2.id, a1.id, a3.id])

        // Assign ungrouped account into gSocial and verify zero duplication
        store.assignAccount(id: u2.id, toGroupId: gSocial.id)
        XCTAssertEqual(store.accounts(inGroupId: gSocial.id).map(\.id), [s1.id, u2.id])
        XCTAssertEqual(store.ungroupedAccounts().map(\.id), [firstDefaultId])

        // Group reorder persists across reload
        store.reorderGroup(id: gSocial.id, toPosition: .up)
        let reloaded = AccountsStore(store: kv, useKeychain: false)
        XCTAssertEqual(reloaded.groups.map(\.id), [gSocial.id, gAI.id])
        XCTAssertEqual(reloaded.accounts(inGroupId: gAI.id).map(\.id), [a2.id, a1.id, a3.id])
        XCTAssertEqual(reloaded.accounts(inGroupId: gSocial.id).map(\.id), [s1.id, u2.id])
    }

    func testCalVerVersionComparisonAndWebResourceDownloadDetection() {
        // CalVer vYY.MMDD.R comparisons
        XCTAssertTrue(AppUpdateHelper.isNewerVersion(remote: "v26.1229.1", current: "1.3.7"))
        XCTAssertTrue(AppUpdateHelper.isNewerVersion(remote: "v26.1229.2", current: "26.1229.1"))
        XCTAssertFalse(AppUpdateHelper.isNewerVersion(remote: "v26.1229.1", current: "26.1229.1"))
        XCTAssertFalse(AppUpdateHelper.isNewerVersion(remote: "v1.3.7", current: "26.1229.1"))

        // Navigation action download triggers (GitHub Releases & archive hosts)
        let releaseIPA = URL(string: "https://github.com/aabacada/muse-launcher-ios/releases/download/v26.1229.1/MuseLauncher-v26.1229.1-unsigned.ipa")!
        let latestZip = URL(string: "https://github.com/owner/repo/releases/latest/download/tool.zip")!
        let codeload = URL(string: "https://codeload.github.com/owner/repo/zip/refs/heads/main")!
        let githubBlobZip = URL(string: "https://github.com/owner/repo/blob/main/archive.zip")!
        let releasesPage = URL(string: "https://github.com/aabacada/muse-launcher-ios/releases")!

        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: false, url: releaseIPA))
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: false, url: latestZip))
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: false, url: codeload))
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: true, url: releasesPage))
        XCTAssertFalse(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: false, url: githubBlobZip))
        XCTAssertFalse(MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: false, url: releasesPage))

        // Navigation response download triggers (Content-Disposition attachment, binary MIME, !canShowMIMEType)
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationResponse(canShowMIMEType: false, contentDisposition: nil, mimeType: "application/octet-stream", url: nil))
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationResponse(canShowMIMEType: true, contentDisposition: "attachment; filename=\"app.sha256\"", mimeType: "text/plain", url: nil))
        XCTAssertTrue(MediaDownloadManager.shouldDownloadNavigationResponse(canShowMIMEType: true, contentDisposition: nil, mimeType: "application/zip", url: nil))
        XCTAssertFalse(MediaDownloadManager.shouldDownloadNavigationResponse(canShowMIMEType: true, contentDisposition: "inline", mimeType: "text/html", url: releasesPage))

        // Long-press downloadable link detection avoids GitHub HTML blob pages
        XCTAssertTrue(MediaDownloadManager.isDownloadableLinkURL(releaseIPA))
        XCTAssertFalse(MediaDownloadManager.isDownloadableLinkURL(githubBlobZip))

        // Filename resolution preserves release asset extensions
        XCTAssertEqual(
            MediaDownloadManager.resolveFileName(suggested: "MuseLauncher-v26.1229.1-unsigned.ipa", mimeType: "application/octet-stream"),
            "MuseLauncher-v26.1229.1-unsigned.ipa"
        )
        XCTAssertEqual(
            MediaDownloadManager.resolveFileName(suggested: "release.tar.gz?token=123", mimeType: "application/gzip"),
            "release.tar.gz"
        )
        XCTAssertEqual(
            MediaDownloadManager.resolveFileName(suggested: "bundle", mimeType: "application/zip"),
            "bundle.zip"
        )
    }

    func testDownloadSpeedConfirmationAndLocalScan() throws {
        // Speed formatting & EMA smoothing
        XCTAssertEqual(MediaDownloadManager.formatSpeed(0), "--")
        XCTAssertEqual(MediaDownloadManager.formatSpeed(-10), "--")
        XCTAssertTrue(MediaDownloadManager.formatSpeed(2_000_000).hasSuffix("/s"))

        let first = MediaDownloadManager.calculateSmoothedSpeed(previousBps: 0, deltaBytes: 1_000_000, deltaSeconds: 0.5)
        XCTAssertEqual(first, 2_000_000, accuracy: 1.0)
        let second = MediaDownloadManager.calculateSmoothedSpeed(previousBps: 2_000_000, deltaBytes: 500_000, deltaSeconds: 0.5)
        XCTAssertEqual(second, 2_000_000 * 0.65 + 1_000_000 * 0.35, accuracy: 1.0)

        // Confirmation queue ordering & resolution
        let manager = MediaDownloadManager()
        var decisions: [String: Bool] = [:]
        manager.requestConfirmation(
            token: "r1",
            fileName: "app.ipa",
            totalBytes: 1024,
            sourceURL: URL(string: "https://github.com/aabacada/muse-launcher-ios/releases/download/v26.1229.2/app.ipa")
        ) { ok in
            decisions["r1"] = ok
        }
        manager.requestConfirmation(
            token: "r2",
            fileName: "checksum.sha256",
            totalBytes: 128,
            sourceURL: URL(string: "https://github.com/aabacada/muse-launcher-ios/releases/download/v26.1229.2/checksum.sha256")
        ) { ok in
            decisions["r2"] = ok
        }
        XCTAssertEqual(manager.pendingConfirmation?.id, "r1")
        XCTAssertEqual(manager.pendingConfirmation?.sourceHost, "github.com")

        manager.confirmPendingDownload(id: "r1")
        XCTAssertEqual(decisions["r1"], true)
        XCTAssertEqual(manager.pendingConfirmation?.id, "r2")

        manager.cancelPendingDownload(id: "r2")
        XCTAssertEqual(decisions["r2"], false)
        XCTAssertNil(manager.pendingConfirmation)

        // Local directory scanning skips hidden files & sorts newest first
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("muse_dl_scan_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let oldFile = tempDir.appendingPathComponent("older.zip")
        let newFile = tempDir.appendingPathComponent("newer.ipa")
        let hiddenFile = tempDir.appendingPathComponent(".DS_Store")
        try Data(repeating: 1, count: 100).write(to: oldFile)
        try Data(repeating: 2, count: 256).write(to: newFile)
        try Data(repeating: 3, count: 16).write(to: hiddenFile)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: oldFile.path)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_600)], ofItemAtPath: newFile.path)

        let scanned = MediaDownloadManager.scanFiles(in: tempDir)
        XCTAssertEqual(scanned.map(\.fileName), ["newer.ipa", "older.zip"])
        XCTAssertEqual(scanned.map(\.fileSize), [256, 100])
    }

    func testBuiltInDownloadDirectorySubfoldersAndRename() throws {
        XCTAssertTrue(AppUpdateHelper.isNewerVersion(remote: "v26.1229.3", current: "26.1229.2"))
        XCTAssertEqual(MediaDownloadManager.sanitizeRelativeSubpath("/../IPA/../Releases/"), "IPA/Releases")

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("muse_builtin_dl_\(UUID().uuidString)", isDirectory: true)
        let sub = tempRoot.appendingPathComponent("IPA", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        try Data(repeating: 7, count: 64).write(to: sub.appendingPathComponent("app.ipa"))
        try Data(repeating: 9, count: 128).write(to: tempRoot.appendingPathComponent("notes.pdf"))

        let scanned = MediaDownloadManager.scanDirectory(in: tempRoot)
        XCTAssertEqual(scanned.folders.map(\.name), ["IPA"])
        XCTAssertEqual(scanned.folders.first?.fileCount, 1)
        XCTAssertEqual(scanned.files.map(\.fileName), ["notes.pdf"])
        XCTAssertEqual(scanned.files.first?.fileSize, 128)
    }

    func testAccountFingerprintPresetsLanguageSwitchRiskAndPersistence() {
        // All 7 region presets exist & evaluate cleanly
        XCTAssertEqual(FingerprintRegion.allCases.count, 7)
        let us = AccountFingerprint.preset(for: .us)
        let jp = AccountFingerprint.preset(for: .jp)
        let cn = AccountFingerprint.preset(for: .cn)
        let hk = AccountFingerprint.preset(for: .hk)
        let sg = AccountFingerprint.preset(for: .sg)
        let kr = AccountFingerprint.preset(for: .kr)
        let gb = AccountFingerprint.preset(for: .gb)

        XCTAssertEqual(us.evaluateRisk().totalScore, 0)
        XCTAssertEqual(us.evaluateRisk().tier, .low)
        XCTAssertEqual(jp.evaluateRisk().totalScore, 0)
        XCTAssertEqual(kr.evaluateRisk().totalScore, 0)
        XCTAssertEqual(gb.evaluateRisk().totalScore, 0)
        XCTAssertEqual(sg.evaluateRisk().totalScore, 2) // UTC+8 offset only
        XCTAssertEqual(hk.evaluateRisk().tier, .low)
        XCTAssertEqual(cn.evaluateRisk().tier, .high)
        XCTAssertGreaterThanOrEqual(cn.evaluateRisk().totalScore, 61)

        XCTAssertTrue(AppUpdateHelper.isNewerVersion(remote: "v27.0101.1", current: "26.1231.1"))
        if let museSelectJS = MuseTextSelectHelper.buildInjectScript(chinese: true) {
            XCTAssertTrue(museSelectJS.contains("__webmultiMuseTextSelectInstalled"))
            XCTAssertTrue(museSelectJS.contains("MuseTextSelect"))
        }
        XCTAssertEqual(cn.shortBadgeText(zh: true), "🇨🇳 中国大陆")

        // 2-button language toggle preserves base region preset & shows badge suffix cleanly
        var customJP = jp
        XCTAssertTrue(customJP.isUsingRegionDefaultLanguage)
        customJP.applySimplifiedChineseLanguage()
        XCTAssertEqual(customJP.timezone, "Asia/Tokyo")
        XCTAssertEqual(customJP.presetKey, "JP")
        XCTAssertTrue(customJP.isUsingSimplifiedChineseLanguage)
        XCTAssertEqual(customJP.languages, "zh-CN, zh-Hans-CN, ja-JP")
        XCTAssertEqual(customJP.shortBadgeText(zh: true), "🇯🇵 日本 · 简中")
        XCTAssertEqual(customJP.shortBadgeText(zh: false), "🇯🇵 Japan · zh-CN")

        // Manual zh-CN entry still preserves base region preset
        customJP.languages = "zh-CN"
        customJP.markCustomIfNeeded()
        XCTAssertEqual(customJP.presetKey, "JP")

        // Non-Simplified-Chinese language or timezone edit switches presetKey to custom
        var nonCnLangJP = customJP
        nonCnLangJP.languages = "fr-FR, fr"
        nonCnLangJP.markCustomIfNeeded()
        XCTAssertEqual(nonCnLangJP.presetKey, "custom")

        var tzChangedJP = customJP
        tzChangedJP.timezone = "Europe/London"
        tzChangedJP.markCustomIfNeeded()
        XCTAssertEqual(tzChangedJP.presetKey, "custom")

        // Restoring region default language keeps JP preset & removes suffix
        customJP.applyRegionPreset(.jp)
        customJP.applySimplifiedChineseLanguage()
        customJP.applyRegionDefaultLanguage()
        XCTAssertEqual(customJP.presetKey, "JP")
        XCTAssertEqual(customJP.languages, "ja-JP, ja, en-US")
        XCTAssertEqual(customJP.shortBadgeText(zh: true), "🇯🇵 日本")

        // Legacy persisted "custom" with baseRegionKey US + zh-CN auto-normalizes back to US
        var legacyDict = AccountFingerprint.preset(for: .us).toDictionary()
        legacyDict["preset_key"] = "custom"
        legacyDict["base_region_key"] = "US"
        legacyDict["languages"] = "zh-CN, zh-Hans-CN, en-US"
        let normalized = AccountFingerprint.fromDictionary(legacyDict)
        XCTAssertEqual(normalized?.presetKey, "US")
        XCTAssertEqual(normalized?.shortBadgeText(zh: true), "🇺🇸 美国 · 简中")

        // Proxy region inference
        XCTAssertEqual(AccountFingerprint.inferRegion(fromProxy: "vless://uuid@example.com:443#🇺🇸US-LA"), .us)
        XCTAssertEqual(AccountFingerprint.inferRegion(fromProxy: "trojan://pw@jp-tokyo.example.com:443#Japan01"), .jp)
        XCTAssertEqual(AccountFingerprint.inferRegion(fromProxy: "ss://abc@host:8388#Singapore"), .sg)
        XCTAssertEqual(AccountFingerprint.inferRegion(fromProxy: "https://user:pass@127.0.0.1:7890"), nil)

        // JS spoof script generation
        let js = WebViewBridgeShims.fingerprintSpoofScript(for: us)
        XCTAssertTrue(js.contains("America/Los_Angeles") || js.contains("America\\/Los_Angeles"))
        XCTAssertTrue(js.contains("getTimezoneOffset"))
        XCTAssertTrue(js.contains("Intl.DateTimeFormat"))

        // AccountJsonCodec round-trip & backward compatibility
        let acctWithFP = Account(id: 10, name: "Claude US", avatar: "C", proxy: "", tags: ["ai"], homeURL: "https://claude.ai/", fingerprint: customJP)
        let json = AccountJsonCodec.toJson([acctWithFP])
        XCTAssertNotNil(json)
        let decoded = AccountJsonCodec.fromJsonOrNull(json)
        XCTAssertEqual(decoded?.count, 1)
        XCTAssertEqual(decoded?.first?.fingerprint, customJP)

        // Legacy JSON without fingerprint key still decodes with nil fingerprint
        let legacyJSON = "[{\"id\":1,\"name\":\"Legacy\",\"avatar\":\"L\",\"proxy\":\"\",\"tags\":[],\"home_url\":\"https://muse.ai/\"}]"
        let legacyDecoded = AccountJsonCodec.fromJsonOrNull(legacyJSON)
        XCTAssertEqual(legacyDecoded?.count, 1)
        XCTAssertNil(legacyDecoded?.first?.fingerprint)
    }

    func testTextSegmentationBigBang() {
        let sample = "Alfie 的账号是 @alfiecg_dev，访问 https://github.com/aabacada/muse-launcher-ios 查看 v27.0101.1 与 127.0.0.1:1999\n第二行测试"
        let words = TextSegmentationHelper.tokenize(sample, granularity: .word)
        let texts = words.map(\.text)
        XCTAssertTrue(texts.contains("@alfiecg_dev"))
        XCTAssertTrue(texts.contains("https://github.com/aabacada/muse-launcher-ios"))
        XCTAssertTrue(texts.contains("v27.0101.1"))
        XCTAssertTrue(texts.contains("127.0.0.1:1999"))

        // Character granularity explodes every non-whitespace character
        let chars = TextSegmentationHelper.tokenize("你好 AI", granularity: .character)
        XCTAssertEqual(chars.map(\.text), ["你", "好", "A", "I"])

        // Smart spacing inserts spaces only between adjacent Latin/number tokens and preserves newlines
        let tokens = [
            TextSegmentationHelper.Token(id: 0, text: "SideStore", paragraphIndex: 0),
            TextSegmentationHelper.Token(id: 1, text: "+", paragraphIndex: 0),
            TextSegmentationHelper.Token(id: 2, text: "LiveContainer", paragraphIndex: 0),
            TextSegmentationHelper.Token(id: 3, text: "你好", paragraphIndex: 1),
            TextSegmentationHelper.Token(id: 4, text: "世界", paragraphIndex: 1)
        ]
        XCTAssertEqual(
            TextSegmentationHelper.assemble(tokens: tokens, selectedIds: Set([0, 1, 2, 3, 4]), smartSpacing: true),
            "SideStore + LiveContainer\n你好世界"
        )
        XCTAssertEqual(
            TextSegmentationHelper.assemble(tokens: tokens, selectedIds: Set([0, 1, 2]), smartSpacing: false),
            "SideStore+LiveContainer"
        )
    }

    func testFullBackupExportInspectRestoreAndEncryption() throws {
        let fm = FileManager.default
        let srcDir = fm.temporaryDirectory.appendingPathComponent("muse_bk_src_\(UUID().uuidString)", isDirectory: true)
        let dstDir = fm.temporaryDirectory.appendingPathComponent("muse_bk_dst_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: srcDir)
            try? fm.removeItem(at: dstDir)
        }

        let srcKV = InMemoryKeyValueStore()
        let srcAccounts = AccountsStore(store: srcKV, useKeychain: false)
        let grp = srcAccounts.addGroup(name: "工作", icon: "briefcase")
        let acct2 = srcAccounts.addAccount(name: "X Work", avatar: "X", proxy: "http://alice:pw@1.2.3.4:8080", tags: ["x"], homeURL: "https://x.com/", groupId: grp.id)
        srcAccounts.themeMode = "dark"
        srcAccounts.pageTranslateBilingual = true

        let srcBookmarks = BookmarksStore(store: srcKV)
        srcBookmarks.add(title: "GitHub", url: "https://github.com/")

        let srcSubs = SubscriptionStore(baseDir: srcDir, useKeychain: false)
        srcSubs.addSubscription(name: "Main Sub", url: "https://example.com/sub")

        let srcAvatars = AvatarStore(baseDir: srcDir)

        // 1. Encrypted export
        let encURL = try FullBackupManager.exportFullBackup(
            accountsStore: srcAccounts,
            bookmarksStore: srcBookmarks,
            subscriptionStore: srcSubs,
            avatarStore: srcAvatars,
            appSupportDir: srcDir,
            appVersion: "27.0101.1",
            options: FullBackupOptions(includeProxyCredentials: true, includeCookies: false, password: "secret-password-123")
        )
        defer { try? fm.removeItem(at: encURL) }

        let inspected = try FullBackupManager.inspectBackup(at: encURL)
        XCTAssertTrue(inspected.manifest.encrypted)
        XCTAssertEqual(inspected.manifest.accountCount, 2)
        XCTAssertEqual(inspected.manifest.groupCount, 1)
        XCTAssertEqual(inspected.manifest.bookmarkCount, 1)
        XCTAssertEqual(inspected.manifest.subscriptionCount, 1)

        // 2. Wrong password fails without mutating destination store
        let dstKV = InMemoryKeyValueStore()
        let dstAccounts = AccountsStore(store: dstKV, useKeychain: false)
        let dstBookmarks = BookmarksStore(store: dstKV)
        let dstSubs = SubscriptionStore(baseDir: dstDir, useKeychain: false)
        let dstAvatars = AvatarStore(baseDir: dstDir)

        XCTAssertThrowsError(try FullBackupManager.restoreFullBackup(
            from: encURL,
            password: "wrong-password",
            strategy: .overwrite,
            accountsStore: dstAccounts,
            bookmarksStore: dstBookmarks,
            subscriptionStore: dstSubs,
            avatarStore: dstAvatars,
            appSupportDir: dstDir
        ))
        XCTAssertEqual(dstAccounts.accounts.count, 1)

        // 3. Correct password overwrites cleanly
        let (summary, _) = try FullBackupManager.restoreFullBackup(
            from: encURL,
            password: "secret-password-123",
            strategy: .overwrite,
            accountsStore: dstAccounts,
            bookmarksStore: dstBookmarks,
            subscriptionStore: dstSubs,
            avatarStore: dstAvatars,
            appSupportDir: dstDir
        )
        XCTAssertEqual(summary.accountsCount, 2)
        XCTAssertEqual(dstAccounts.groups.first?.name, "工作")
        XCTAssertEqual(dstAccounts.findById(acct2.id)?.proxy, "http://alice:pw@1.2.3.4:8080")
        XCTAssertEqual(dstAccounts.themeMode, "dark")
        XCTAssertTrue(dstAccounts.pageTranslateBilingual)
        XCTAssertEqual(dstBookmarks.bookmarks.count, 1)
        XCTAssertEqual(dstSubs.subscriptions.count, 1)

        // 4. Smart merge keeps existing local-only account & bookmark
        let extra = dstAccounts.addAccount(name: "Local Only", avatar: "L", proxy: "")
        dstBookmarks.add(title: "Local Site", url: "https://example.org/")
        let _ = try FullBackupManager.restoreFullBackup(
            from: encURL,
            password: "secret-password-123",
            strategy: .merge,
            accountsStore: dstAccounts,
            bookmarksStore: dstBookmarks,
            subscriptionStore: dstSubs,
            avatarStore: dstAvatars,
            appSupportDir: dstDir
        )
        XCTAssertNotNil(dstAccounts.findById(extra.id))
        XCTAssertEqual(dstBookmarks.bookmarks.count, 2)
    }

    func testWebDAVPresetsURLAndPropfindXML() {
        XCTAssertEqual(WebDAVPreset.opendrive.title, "OpenDrive")
        XCTAssertEqual(WebDAVPreset.opendrive.defaultServerURL, "https://webdav.opendrive.com")
        XCTAssertEqual(
            WebDAVClient.normalizedDirectoryURL(serverURL: "https://webdav.opendrive.com", remoteDirectory: "/MuseLauncherBackup/")?.absoluteString,
            "https://webdav.opendrive.com/MuseLauncherBackup/"
        )
        XCTAssertEqual(
            WebDAVClient.remoteFileURL(serverURL: "https://dav.jianguoyun.com/dav/", remoteDirectory: "MuseLauncherBackup", fileName: "backup.zip")?.absoluteString,
            "https://dav.jianguoyun.com/dav/MuseLauncherBackup/backup.zip"
        )

        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/MuseLauncherBackup/</D:href>
            <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat>
          </D:response>
          <D:response>
            <D:href>/MuseLauncherBackup/MuseBackup-old.zip</D:href>
            <D:propstat><D:prop>
              <D:getcontentlength>1024</D:getcontentlength>
              <D:getlastmodified>Tue, 30 Dec 2026 10:00:00 GMT</D:getlastmodified>
              <D:resourcetype/>
            </D:prop></D:propstat>
          </D:response>
          <D:response>
            <D:href>/MuseLauncherBackup/MuseBackup-new.zip</D:href>
            <D:propstat><D:prop>
              <D:getcontentlength>2048</D:getcontentlength>
              <D:getlastmodified>Fri, 01 Jan 2027 04:00:00 GMT</D:getlastmodified>
              <D:resourcetype/>
            </D:prop></D:propstat>
          </D:response>
          <D:response>
            <D:href>/MuseLauncherBackup/readme.txt</D:href>
            <D:propstat><D:prop><D:getcontentlength>10</D:getcontentlength><D:resourcetype/></D:prop></D:propstat>
          </D:response>
        </D:multistatus>
        """
        let baseURL = URL(string: "https://webdav.opendrive.com/MuseLauncherBackup/")!
        let parsed = WebDAVClient.parsePropfindXML(Data(xml.utf8), baseURL: baseURL)
        XCTAssertEqual(parsed.map(\.name), ["MuseBackup-new.zip", "MuseBackup-old.zip"])
        XCTAssertEqual(parsed.map(\.sizeBytes), [2048, 1024])
    }
}
