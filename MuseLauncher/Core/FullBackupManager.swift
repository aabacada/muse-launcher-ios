import CommonCrypto
import CryptoKit
import Foundation
import ZIPFoundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(WebKit)
import WebKit
#endif

public struct FullBackupOptions: Equatable {
    public var includeProxyCredentials: Bool
    public var includeCookies: Bool
    public var password: String?

    public init(includeProxyCredentials: Bool = true, includeCookies: Bool = false, password: String? = nil) {
        self.includeProxyCredentials = includeProxyCredentials
        self.includeCookies = includeCookies
        let trimmed = password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.password = trimmed.isEmpty ? nil : trimmed
    }

    public var isEncrypted: Bool {
        guard let password else { return false }
        return !password.isEmpty
    }
}

public enum RestoreStrategy: String, CaseIterable, Equatable {
    case overwrite
    case merge
}

public struct FullBackupManifest: Codable, Equatable {
    public let schemaVersion: Int
    public let appVersion: String
    public let deviceName: String
    public let createdAtMs: Int64
    public let encrypted: Bool
    public let includesProxyCredentials: Bool
    public let includesCookies: Bool
    public let accountCount: Int
    public let groupCount: Int
    public let avatarCount: Int
    public let subscriptionCount: Int
    public let bookmarkCount: Int
    public let sharedSpaceCount: Int
    public let mergedPoolCount: Int
    public let workflowCount: Int
    public let pluginCount: Int
}

public enum FullBackupError: LocalizedError, Equatable {
    case invalidArchive(String)
    case missingManifest
    case passwordRequired
    case wrongPassword
    case corruptedPayload
    case ioError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive(let msg): return "备份压缩包无效：\(msg)"
        case .missingManifest: return "备份包缺少 manifest.json 清单"
        case .passwordRequired: return "此备份已开启 AES-256 加密，请输入解密密码"
        case .wrongPassword: return "解密密码错误或备份数据已损坏"
        case .corruptedPayload: return "备份数据载荷已损坏"
        case .ioError(let msg): return "读写备份文件失败：\(msg)"
        }
    }
}

public struct FullBackupInspectResult: Identifiable, Equatable {
    public let id = UUID()
    public let fileURL: URL
    public let fileName: String
    public let fileSizeBytes: Int64
    public let manifest: FullBackupManifest
    public let deleteFileOnDismiss: Bool

    public init(fileURL: URL, fileName: String, fileSizeBytes: Int64, manifest: FullBackupManifest, deleteFileOnDismiss: Bool = false) {
        self.fileURL = fileURL
        self.fileName = fileName
        self.fileSizeBytes = fileSizeBytes
        self.manifest = manifest
        self.deleteFileOnDismiss = deleteFileOnDismiss
    }
}

public struct FullBackupRestoreSummary: Equatable {
    public let accountsCount: Int
    public let groupsCount: Int
    public let avatarsCount: Int
    public let subscriptionsCount: Int
    public let bookmarksCount: Int
    public let cookiesAccountsCount: Int
}

/// Full application `.zip` backup & restore engine using `ZIPFoundation` and `CryptoKit` AES-256-GCM.
public enum FullBackupManager {
    public static let currentSchemaVersion = 1
    private static let encMagic = Data("MUSEENC1".utf8) // 8 bytes
    private static let saltLength = 16
    private static let pbkdf2Iterations: UInt32 = 100_000
    private static let maxArchiveBytes: Int64 = 250 * 1024 * 1024

    private struct AccountsPayload: Codable {
        let accountsJSON: String
        let groups: [AccountGroup]
        let currentId: Int64?
    }

    private struct SerializableCookie: Codable {
        let properties: [String: String]
        let isSecure: Bool
        let isHTTPOnly: Bool
        let expiresAt: TimeInterval?
    }

    public static func currentDeviceName() -> String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "iOS Device"
        #endif
    }

    public static func defaultFileName(appVersion: String = AppUpdateHelper.currentAppVersion(), date: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd_HHmmss"
        let cleanVer = appVersion.replacingOccurrences(of: "[^0-9A-Za-z._-]", with: "", options: .regularExpression)
        return "MuseBackup-v\(cleanVer)-\(fmt.string(from: date)).zip"
    }

    // MARK: - AES-256-GCM Encryption (PBKDF2-HMAC-SHA256)

    public static func encryptPayload(_ plaintext: Data, password: String) throws -> Data {
        var salt = Data(count: saltLength)
        let status = salt.withUnsafeMutableBytes { buf in
            SecRandomCopyBytes(kSecRandomDefault, saltLength, buf.baseAddress!)
        }
        guard status == errSecSuccess else {
            throw FullBackupError.ioError("Failed to generate random salt")
        }
        let keyData = try deriveKey(password: password, salt: salt)
        let symmetricKey = SymmetricKey(data: keyData)
        let sealed = try AES.GCM.seal(plaintext, using: symmetricKey)
        guard let combined = sealed.combined else {
            throw FullBackupError.corruptedPayload
        }
        var out = Data()
        out.append(encMagic)
        out.append(salt)
        out.append(combined)
        return out
    }

    public static func decryptPayload(_ ciphertext: Data, password: String) throws -> Data {
        let minLen = encMagic.count + saltLength + 12 + 16
        guard ciphertext.count >= minLen, ciphertext.prefix(encMagic.count) == encMagic else {
            throw FullBackupError.corruptedPayload
        }
        let saltStart = encMagic.count
        let salt = ciphertext.subdata(in: saltStart..<(saltStart + saltLength))
        let combined = ciphertext.subdata(in: (saltStart + saltLength)..<ciphertext.count)
        let keyData = try deriveKey(password: password, salt: salt)
        let symmetricKey = SymmetricKey(data: keyData)
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: symmetricKey)
        } catch {
            throw FullBackupError.wrongPassword
        }
    }

    private static func deriveKey(password: String, salt: Data) throws -> Data {
        let pwdData = Data(password.utf8)
        var derived = Data(count: 32)
        let rc = derived.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                pwdData.withUnsafeBytes { pwdPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwdPtr.bindMemory(to: Int8.self).baseAddress,
                        pwdData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        pbkdf2Iterations,
                        derivedPtr.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard rc == kCCSuccess else {
            throw FullBackupError.ioError("PBKDF2 key derivation failed")
        }
        return derived
    }

    // MARK: - Export

    public static func exportFullBackup(
        accountsStore: AccountsStore,
        bookmarksStore: BookmarksStore,
        subscriptionStore: SubscriptionStore,
        avatarStore: AvatarStore,
        appSupportDir: URL = AccountsStore.appSupportDirectory(),
        appVersion: String = AppUpdateHelper.currentAppVersion(),
        options: FullBackupOptions,
        cookiesByAccountId: [Int64: [[String: Any]]] = [:]
    ) throws -> URL {
        let fm = FileManager.default
        let workRoot = fm.temporaryDirectory.appendingPathComponent("muse_export_\(UUID().uuidString)", isDirectory: true)
        let payloadDir = workRoot.appendingPathComponent("payload", isDirectory: true)
        let finalStageDir = workRoot.appendingPathComponent("final", isDirectory: true)
        try fm.createDirectory(at: payloadDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: finalStageDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workRoot) }

        // 1. Accounts & Groups
        let exportedAccounts = accountsStore.accounts.map { src in
            Account(
                id: src.id,
                name: src.name,
                avatar: src.avatar,
                hasImage: src.hasImage,
                shortcutToken: src.shortcutToken,
                proxy: options.includeProxyCredentials ? src.proxy : AccountBackup.stripProxyCredentials(src.proxy),
                tags: src.tags,
                homeURL: src.homeURL,
                groupId: src.groupId,
                fingerprint: src.fingerprint
            )
        }
        let accountsJSON = AccountJsonCodec.toJson(exportedAccounts) ?? "[]"
        let accountsPayload = AccountsPayload(
            accountsJSON: accountsJSON,
            groups: accountsStore.groups,
            currentId: accountsStore.currentId
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try encoder.encode(accountsPayload).write(to: payloadDir.appendingPathComponent("accounts.json"), options: .atomic)

        // 2. Global Settings
        let settings = accountsStore.exportGlobalSettings()
        try encoder.encode(settings).write(to: payloadDir.appendingPathComponent("settings.json"), options: .atomic)

        // 3. Subscriptions
        let subs = subscriptionStore.subscriptions
        try encoder.encode(subs).write(to: payloadDir.appendingPathComponent("subscriptions.json"), options: .atomic)

        // 4. Bookmarks
        let bookmarks = bookmarksStore.bookmarks
        try encoder.encode(bookmarks).write(to: payloadDir.appendingPathComponent("bookmarks.json"), options: .atomic)

        // 5. Avatars
        var avatarCount = 0
        let avatarsSrc = appSupportDir.appendingPathComponent("avatars", isDirectory: true)
        if fm.fileExists(atPath: avatarsSrc.path) {
            let avatarsDst = payloadDir.appendingPathComponent("avatars", isDirectory: true)
            try fm.createDirectory(at: avatarsDst, withIntermediateDirectories: true)
            let files = (try? fm.contentsOfDirectory(at: avatarsSrc, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for f in files where f.pathExtension.lowercased() == "png" {
                try? fm.copyItem(at: f, to: avatarsDst.appendingPathComponent(f.lastPathComponent))
                avatarCount += 1
            }
        }

        // 6. Engines (merged_pools.json, shared_spaces, workflows, plugins, plugin_data)
        let enginesDst = payloadDir.appendingPathComponent("engines", isDirectory: true)
        try fm.createDirectory(at: enginesDst, withIntermediateDirectories: true)

        var mergedPoolCount = 0
        let mergedPoolsSrc = appSupportDir.appendingPathComponent("merged_pools.json")
        if fm.fileExists(atPath: mergedPoolsSrc.path) {
            try? fm.copyItem(at: mergedPoolsSrc, to: enginesDst.appendingPathComponent("merged_pools.json"))
            mergedPoolCount = MergedPoolStore(baseDir: appSupportDir).pools.count
        }

        let sharedSpaceCount = copyDirectoryIfExists(
            from: appSupportDir.appendingPathComponent("shared_spaces", isDirectory: true),
            to: enginesDst.appendingPathComponent("shared_spaces", isDirectory: true)
        )
        let workflowCount = copyDirectoryIfExists(
            from: appSupportDir.appendingPathComponent("workflows", isDirectory: true),
            to: enginesDst.appendingPathComponent("workflows", isDirectory: true)
        )
        let pluginCount = copyDirectoryIfExists(
            from: appSupportDir.appendingPathComponent("plugins", isDirectory: true),
            to: enginesDst.appendingPathComponent("plugins", isDirectory: true)
        )
        _ = copyDirectoryIfExists(
            from: appSupportDir.appendingPathComponent("plugin_data", isDirectory: true),
            to: enginesDst.appendingPathComponent("plugin_data", isDirectory: true)
        )

        // 7. Optional WebView Cookies
        var cookieIncluded = false
        if options.includeCookies && !cookiesByAccountId.isEmpty {
            let cookiesDst = payloadDir.appendingPathComponent("cookies", isDirectory: true)
            try fm.createDirectory(at: cookiesDst, withIntermediateDirectories: true)
            for (acctId, propsList) in cookiesByAccountId where !propsList.isEmpty {
                let encoded = propsList.map { serializeCookieProps($0) }
                try encoder.encode(encoded).write(to: cookiesDst.appendingPathComponent("acct_\(acctId).json"), options: .atomic)
                cookieIncluded = true
            }
        }

        // 8. Manifest
        let manifest = FullBackupManifest(
            schemaVersion: currentSchemaVersion,
            appVersion: appVersion,
            deviceName: currentDeviceName(),
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            encrypted: options.isEncrypted,
            includesProxyCredentials: options.includeProxyCredentials,
            includesCookies: cookieIncluded,
            accountCount: exportedAccounts.count,
            groupCount: accountsStore.groups.count,
            avatarCount: avatarCount,
            subscriptionCount: subs.count,
            bookmarkCount: bookmarks.count,
            sharedSpaceCount: sharedSpaceCount,
            mergedPoolCount: mergedPoolCount,
            workflowCount: workflowCount,
            pluginCount: pluginCount
        )
        let manifestData = try encoder.encode(manifest)

        // 9. Package final ZIP (either encrypted payload.enc + manifest.json, or plain entries + manifest.json)
        if let password = options.password, !password.isEmpty {
            let payloadZip = workRoot.appendingPathComponent("payload.zip")
            try fm.zipItem(at: payloadDir, to: payloadZip, shouldKeepParent: false)
            let rawPayload = try Data(contentsOf: payloadZip)
            let encryptedData = try encryptPayload(rawPayload, password: password)
            try manifestData.write(to: finalStageDir.appendingPathComponent("manifest.json"), options: .atomic)
            try encryptedData.write(to: finalStageDir.appendingPathComponent("payload.enc"), options: .atomic)
        } else {
            try manifestData.write(to: payloadDir.appendingPathComponent("manifest.json"), options: .atomic)
            for item in try fm.contentsOfDirectory(at: payloadDir, includingPropertiesForKeys: nil) {
                try fm.moveItem(at: item, to: finalStageDir.appendingPathComponent(item.lastPathComponent))
            }
        }

        let outputURL = fm.temporaryDirectory.appendingPathComponent(defaultFileName(appVersion: appVersion))
        try? fm.removeItem(at: outputURL)
        try fm.zipItem(at: finalStageDir, to: outputURL, shouldKeepParent: false)
        return outputURL
    }

    // MARK: - Inspect

    public static func inspectBackup(at zipURL: URL, deleteFileOnDismiss: Bool = false) throws -> FullBackupInspectResult {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: zipURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 && size <= maxArchiveBytes else {
            throw FullBackupError.invalidArchive("文件大小超出限制或为空")
        }

        let archive = try openSafeArchive(at: zipURL)
        guard let manifestEntry = archive["manifest.json"] else {
            throw FullBackupError.missingManifest
        }
        var manifestData = Data()
        _ = try archive.extract(manifestEntry) { chunk in
            manifestData.append(chunk)
        }
        guard let manifest = try? JSONDecoder().decode(FullBackupManifest.self, from: manifestData) else {
            throw FullBackupError.missingManifest
        }
        return FullBackupInspectResult(
            fileURL: zipURL,
            fileName: zipURL.lastPathComponent,
            fileSizeBytes: size,
            manifest: manifest,
            deleteFileOnDismiss: deleteFileOnDismiss
        )
    }

    // MARK: - Restore

    public static func restoreFullBackup(
        from zipURL: URL,
        password: String?,
        strategy: RestoreStrategy,
        accountsStore: AccountsStore,
        bookmarksStore: BookmarksStore,
        subscriptionStore: SubscriptionStore,
        avatarStore: AvatarStore,
        appSupportDir: URL = AccountsStore.appSupportDirectory()
    ) throws -> (FullBackupRestoreSummary, [Int64: [[String: Any]]]) {
        let fm = FileManager.default
        let stageRoot = fm.temporaryDirectory.appendingPathComponent("muse_restore_\(UUID().uuidString)", isDirectory: true)
        let outerDir = stageRoot.appendingPathComponent("outer", isDirectory: true)
        let payloadDir = stageRoot.appendingPathComponent("payload", isDirectory: true)
        try fm.createDirectory(at: outerDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: payloadDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageRoot) }

        try extractSafeArchive(at: zipURL, to: outerDir)

        let manifestURL = outerDir.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(FullBackupManifest.self, from: manifestData) else {
            throw FullBackupError.missingManifest
        }

        let dataDir: URL
        if manifest.encrypted {
            let trimmedPwd = password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmedPwd.isEmpty else {
                throw FullBackupError.passwordRequired
            }
            let encURL = outerDir.appendingPathComponent("payload.enc")
            guard let encData = try? Data(contentsOf: encURL) else {
                throw FullBackupError.corruptedPayload
            }
            let decryptedZipData = try decryptPayload(encData, password: trimmedPwd)
            let decryptedZipURL = stageRoot.appendingPathComponent("decrypted.zip")
            try decryptedZipData.write(to: decryptedZipURL, options: .atomic)
            try extractSafeArchive(at: decryptedZipURL, to: payloadDir)
            dataDir = payloadDir
        } else {
            dataDir = outerDir
        }

        // Validate accounts payload before mutating local state
        let accountsURL = dataDir.appendingPathComponent("accounts.json")
        guard let accountsData = try? Data(contentsOf: accountsURL),
              let accountsPayload = try? JSONDecoder().decode(AccountsPayload.self, from: accountsData),
              let decodedAccounts = AccountJsonCodec.fromJsonOrNull(accountsPayload.accountsJSON) else {
            throw FullBackupError.corruptedPayload
        }

        // 1. Groups & Accounts
        if strategy == .overwrite {
            accountsStore.replaceAllAccountsAndGroups(
                accounts: decodedAccounts,
                groups: accountsPayload.groups,
                currentId: accountsPayload.currentId
            )
        } else {
            accountsStore.mergeGroups(accountsPayload.groups)
            accountsStore.importAccounts(decodedAccounts)
        }

        // 2. Global Settings
        if let settingsData = try? Data(contentsOf: dataDir.appendingPathComponent("settings.json")),
           let settings = try? JSONDecoder().decode(AccountsStore.GlobalSettingsSnapshot.self, from: settingsData) {
            accountsStore.applyGlobalSettings(settings)
        }

        // 3. Subscriptions
        var subsCount = 0
        if let subsData = try? Data(contentsOf: dataDir.appendingPathComponent("subscriptions.json")),
           let subs = try? JSONDecoder().decode([ProxySubscription].self, from: subsData) {
            subsCount = subs.count
            if strategy == .overwrite {
                subscriptionStore.replaceAll(subs)
            } else {
                subscriptionStore.merge(subs)
            }
        }

        // 4. Bookmarks
        var bmCount = 0
        if let bmData = try? Data(contentsOf: dataDir.appendingPathComponent("bookmarks.json")),
           let bms = try? JSONDecoder().decode([Bookmark].self, from: bmData) {
            bmCount = bms.count
            if strategy == .overwrite {
                bookmarksStore.replaceAll(bms)
            } else {
                bookmarksStore.merge(bms)
            }
        }

        // 5. Avatars
        var avatarsCount = 0
        let avatarsSrc = dataDir.appendingPathComponent("avatars", isDirectory: true)
        let avatarsDst = appSupportDir.appendingPathComponent("avatars", isDirectory: true)
        if strategy == .overwrite && fm.fileExists(atPath: avatarsDst.path) {
            try? fm.removeItem(at: avatarsDst)
        }
        try? fm.createDirectory(at: avatarsDst, withIntermediateDirectories: true)
        if fm.fileExists(atPath: avatarsSrc.path) {
            let files = (try? fm.contentsOfDirectory(at: avatarsSrc, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for file in files where file.pathExtension.lowercased() == "png" {
                let target = avatarsDst.appendingPathComponent(file.lastPathComponent)
                try? fm.removeItem(at: target)
                try? fm.copyItem(at: file, to: target)
                avatarsCount += 1
            }
        }
        avatarStore.clearMemoryCache()
        for acct in accountsStore.accounts {
            accountsStore.setAccountHasImage(id: acct.id, hasImage: avatarStore.exists(for: acct.id))
        }

        // 6. Engines
        let enginesSrc = dataDir.appendingPathComponent("engines", isDirectory: true)
        let mergedSrc = enginesSrc.appendingPathComponent("merged_pools.json")
        if fm.fileExists(atPath: mergedSrc.path) {
            let mergedDst = appSupportDir.appendingPathComponent("merged_pools.json")
            if strategy == .overwrite || !fm.fileExists(atPath: mergedDst.path) {
                try? fm.removeItem(at: mergedDst)
                try? fm.copyItem(at: mergedSrc, to: mergedDst)
            }
        }
        for folder in ["shared_spaces", "workflows", "plugins", "plugin_data"] {
            restoreDirectory(
                from: enginesSrc.appendingPathComponent(folder, isDirectory: true),
                to: appSupportDir.appendingPathComponent(folder, isDirectory: true),
                overwrite: strategy == .overwrite
            )
        }

        // 7. Optional Cookies
        var restoredCookies: [Int64: [[String: Any]]] = [:]
        let cookiesSrc = dataDir.appendingPathComponent("cookies", isDirectory: true)
        if fm.fileExists(atPath: cookiesSrc.path) {
            let files = (try? fm.contentsOfDirectory(at: cookiesSrc, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for file in files where file.pathExtension.lowercased() == "json" {
                let name = file.deletingPathExtension().lastPathComponent
                guard name.hasPrefix("acct_"),
                      let acctId = Int64(name.dropFirst(5)),
                      let data = try? Data(contentsOf: file),
                      let items = try? JSONDecoder().decode([SerializableCookie].self, from: data) else {
                    continue
                }
                restoredCookies[acctId] = items.map { deserializeCookieProps($0) }
            }
        }

        let summary = FullBackupRestoreSummary(
            accountsCount: decodedAccounts.count,
            groupsCount: accountsPayload.groups.count,
            avatarsCount: avatarsCount,
            subscriptionsCount: subsCount,
            bookmarksCount: bmCount,
            cookiesAccountsCount: restoredCookies.count
        )
        return (summary, restoredCookies)
    }

    // MARK: - WebKit Cookie Helpers

    #if canImport(WebKit)
    @MainActor
    public static func collectCookies(for accounts: [Account]) async -> [Int64: [[String: Any]]] {
        var result: [Int64: [[String: Any]]] = [:]
        for acct in accounts {
            let ds = WKWebsiteDataStore(forIdentifier: acct.dataStoreUUID)
            let cookies = await withCheckedContinuation { (cont: CheckedContinuation<[HTTPCookie], Never>) in
                ds.httpCookieStore.getAllCookies { list in
                    cont.resume(returning: list)
                }
            }
            var rawList: [[String: Any]] = []
            for c in cookies {
                if let props = c.properties {
                    var strDict: [String: Any] = [:]
                    for (k, v) in props {
                        strDict[k.rawValue] = v
                    }
                    rawList.append(strDict)
                }
            }
            if !rawList.isEmpty {
                result[acct.id] = rawList
            }
        }
        return result
    }

    @MainActor
    public static func restoreCookies(_ map: [Int64: [[String: Any]]], accounts: [Account]) async {
        for acct in accounts {
            guard let items = map[acct.id], !items.isEmpty else { continue }
            let ds = WKWebsiteDataStore(forIdentifier: acct.dataStoreUUID)
            for rawProps in items {
                var props: [HTTPCookiePropertyKey: Any] = [:]
                for (k, v) in rawProps {
                    props[HTTPCookiePropertyKey(k)] = v
                }
                guard let cookie = HTTPCookie(properties: props) else { continue }
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    ds.httpCookieStore.setCookie(cookie) {
                        cont.resume()
                    }
                }
            }
        }
    }
    #endif

    // MARK: - Safe ZIP Helpers

    private static func openSafeArchive(at zipURL: URL) throws -> Archive {
        guard let archive = Archive(url: zipURL, accessMode: .read) else {
            throw FullBackupError.invalidArchive("无法读取 ZIP 文件")
        }
        for entry in archive {
            let path = entry.path.replacingOccurrences(of: "\\", with: "/")
            if path.isEmpty || path.hasPrefix("/") || path.contains("..") || path.contains(":") {
                throw FullBackupError.invalidArchive("检测到不安全的 ZIP 路径")
            }
        }
        return archive
    }

    private static func extractSafeArchive(at zipURL: URL, to destination: URL) throws {
        let fm = FileManager.default
        let archive = try openSafeArchive(at: zipURL)
        for entry in archive {
            let cleanPath = entry.path.replacingOccurrences(of: "\\", with: "/")
            let targetURL = destination.appendingPathComponent(cleanPath)
            if entry.type == .directory {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try archive.extract(entry, to: targetURL)
            }
        }
    }

    private static func copyDirectoryIfExists(from src: URL, to dst: URL) -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path) else { return 0 }
        let items = (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        guard !items.isEmpty else { return 0 }
        try? fm.copyItem(at: src, to: dst)
        return items.count
    }

    private static func restoreDirectory(from src: URL, to dst: URL, overwrite: Bool) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path) else { return }
        if overwrite {
            try? fm.removeItem(at: dst)
            try? fm.copyItem(at: src, to: dst)
            return
        }
        try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
        let items = (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for item in items {
            let target = dst.appendingPathComponent(item.lastPathComponent)
            try? fm.removeItem(at: target)
            try? fm.copyItem(at: item, to: target)
        }
    }

    private static func serializeCookieProps(_ props: [String: Any]) -> SerializableCookie {
        var strMap: [String: String] = [:]
        var isSecure = false
        var isHTTPOnly = false
        var expiresAt: TimeInterval?

        for (k, v) in props {
            if k == HTTPCookiePropertyKey.secure.rawValue {
                if let b = v as? Bool { isSecure = b }
                else if let s = v as? String { isSecure = (s.uppercased() == "TRUE" || s == "1") }
            } else if k == "HttpOnly" {
                if let b = v as? Bool { isHTTPOnly = b }
                else if let s = v as? String { isHTTPOnly = (s.uppercased() == "TRUE" || s == "1") }
            } else if k == HTTPCookiePropertyKey.expires.rawValue, let d = v as? Date {
                expiresAt = d.timeIntervalSince1970
            } else if let s = v as? String {
                strMap[k] = s
            } else if let n = v as? NSNumber {
                strMap[k] = n.stringValue
            }
        }
        return SerializableCookie(properties: strMap, isSecure: isSecure, isHTTPOnly: isHTTPOnly, expiresAt: expiresAt)
    }

    private static func deserializeCookieProps(_ sc: SerializableCookie) -> [String: Any] {
        var out: [String: Any] = sc.properties
        if sc.isSecure {
            out[HTTPCookiePropertyKey.secure.rawValue] = "TRUE"
        }
        if sc.isHTTPOnly {
            out["HttpOnly"] = "TRUE"
        }
        if let exp = sc.expiresAt {
            out[HTTPCookiePropertyKey.expires.rawValue] = Date(timeIntervalSince1970: exp)
        }
        return out
    }
}
