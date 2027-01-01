import Foundation
import Security

public enum WebDAVPreset: String, CaseIterable, Identifiable {
    case jianguoyun
    case alist
    case opendrive
    case customNAS

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .jianguoyun: return "坚果云"
        case .alist: return "Alist"
        case .opendrive: return "OpenDrive"
        case .customNAS: return "自定义 NAS"
        }
    }

    public var defaultServerURL: String {
        switch self {
        case .jianguoyun: return "https://dav.jianguoyun.com/dav/"
        case .alist: return "https://alist.example.com/dav/"
        case .opendrive: return "https://webdav.opendrive.com"
        case .customNAS: return "http://192.168.1.20:5005/"
        }
    }

    public var defaultRemoteDir: String {
        "/MuseLauncherBackup/"
    }
}

public enum WebDAVAutoFrequency: String, CaseIterable, Identifiable, Codable {
    case daily
    case every3Days
    case weekly
    case onAccountChange

    public var id: String { rawValue }

    public func label(zh: Bool) -> String {
        switch self {
        case .daily: return zh ? "每天" : "Daily"
        case .every3Days: return zh ? "每 3 天" : "Every 3 days"
        case .weekly: return zh ? "每周" : "Weekly"
        case .onAccountChange: return zh ? "账号变更后" : "On account change"
        }
    }

    public var intervalSeconds: TimeInterval? {
        switch self {
        case .daily: return 24 * 3600
        case .every3Days: return 3 * 24 * 3600
        case .weekly: return 7 * 24 * 3600
        case .onAccountChange: return nil
        }
    }
}

public struct WebDAVConfig: Equatable {
    public var serverURL: String
    public var username: String
    public var password: String
    public var remoteDirectory: String
    public var autoBackupEnabled: Bool
    public var autoFrequency: WebDAVAutoFrequency
    public var retentionCount: Int
    public var includeProxyCredentials: Bool
    public var includeCookies: Bool
    public var backupPassword: String
    public var lastBackupTimestamp: TimeInterval

    public init(
        serverURL: String = WebDAVPreset.jianguoyun.defaultServerURL,
        username: String = "",
        password: String = "",
        remoteDirectory: String = "/MuseLauncherBackup/",
        autoBackupEnabled: Bool = false,
        autoFrequency: WebDAVAutoFrequency = .daily,
        retentionCount: Int = 5,
        includeProxyCredentials: Bool = true,
        includeCookies: Bool = false,
        backupPassword: String = "",
        lastBackupTimestamp: TimeInterval = 0
    ) {
        self.serverURL = serverURL
        self.username = username
        self.password = password
        self.remoteDirectory = remoteDirectory
        self.autoBackupEnabled = autoBackupEnabled
        self.autoFrequency = autoFrequency
        self.retentionCount = retentionCount
        self.includeProxyCredentials = includeProxyCredentials
        self.includeCookies = includeCookies
        self.backupPassword = backupPassword
        self.lastBackupTimestamp = lastBackupTimestamp
    }

    public var isConfigured: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && WebDAVClient.normalizedDirectoryURL(serverURL: serverURL, remoteDirectory: remoteDirectory) != nil
    }
}

public final class WebDAVConfigStore {
    private static let service = "com.aabacada.muselauncher.webdav"
    private static let keyServerURL = "webdav.server_url"
    private static let keyUsername = "webdav.username"
    private static let keyPasswordFallback = "webdav.password_fb"
    private static let keyRemoteDir = "webdav.remote_dir"
    private static let keyAutoEnabled = "webdav.auto_enabled"
    private static let keyAutoFreq = "webdav.auto_freq"
    private static let keyRetention = "webdav.retention"
    private static let keyIncCreds = "webdav.inc_creds"
    private static let keyIncCookies = "webdav.inc_cookies"
    private static let keyBackupPwdFallback = "webdav.backup_pwd_fb"
    private static let keyLastBackup = "webdav.last_backup_ts"

    private let kv: KeyValueStore
    private let useKeychain: Bool

    public init(store: KeyValueStore = UserDefaultsStore(), useKeychain: Bool = true) {
        self.kv = store
        self.useKeychain = useKeychain
    }

    public func load() -> WebDAVConfig {
        let freqRaw = kv.string(forKey: Self.keyAutoFreq) ?? WebDAVAutoFrequency.daily.rawValue
        let freq = WebDAVAutoFrequency(rawValue: freqRaw) ?? .daily
        let retention = max(1, Int(kv.int64(forKey: Self.keyRetention) ?? 5))
        return WebDAVConfig(
            serverURL: kv.string(forKey: Self.keyServerURL) ?? WebDAVPreset.jianguoyun.defaultServerURL,
            username: kv.string(forKey: Self.keyUsername) ?? "",
            password: loadSecret(account: "dav_pass", fallbackKey: Self.keyPasswordFallback),
            remoteDirectory: kv.string(forKey: Self.keyRemoteDir) ?? "/MuseLauncherBackup/",
            autoBackupEnabled: kv.bool(forKey: Self.keyAutoEnabled) ?? false,
            autoFrequency: freq,
            retentionCount: retention,
            includeProxyCredentials: kv.bool(forKey: Self.keyIncCreds) ?? true,
            includeCookies: kv.bool(forKey: Self.keyIncCookies) ?? false,
            backupPassword: loadSecret(account: "backup_pass", fallbackKey: Self.keyBackupPwdFallback),
            lastBackupTimestamp: kv.double(forKey: Self.keyLastBackup) ?? 0
        )
    }

    public func save(_ config: WebDAVConfig) {
        kv.set(config.serverURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.keyServerURL)
        kv.set(config.username.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.keyUsername)
        saveSecret(config.password, account: "dav_pass", fallbackKey: Self.keyPasswordFallback)
        kv.set(config.remoteDirectory.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.keyRemoteDir)
        kv.set(config.autoBackupEnabled, forKey: Self.keyAutoEnabled)
        kv.set(config.autoFrequency.rawValue, forKey: Self.keyAutoFreq)
        kv.set(Int64(max(1, config.retentionCount)), forKey: Self.keyRetention)
        kv.set(config.includeProxyCredentials, forKey: Self.keyIncCreds)
        kv.set(config.includeCookies, forKey: Self.keyIncCookies)
        saveSecret(config.backupPassword, account: "backup_pass", fallbackKey: Self.keyBackupPwdFallback)
        kv.set(config.lastBackupTimestamp, forKey: Self.keyLastBackup)
    }

    private func saveSecret(_ value: String, account: String, fallbackKey: String) {
        guard useKeychain else {
            kv.set(value, forKey: fallbackKey)
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        if value.isEmpty {
            kv.remove(forKey: fallbackKey)
            return
        }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(add as CFDictionary, nil) == errSecSuccess {
            kv.remove(forKey: fallbackKey)
        } else {
            kv.set(value, forKey: fallbackKey)
        }
    }

    private func loadSecret(account: String, fallbackKey: String) -> String {
        if useKeychain {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data,
               let str = String(data: data, encoding: .utf8) {
                return str
            }
        }
        return kv.string(forKey: fallbackKey) ?? ""
    }
}

public struct WebDAVRemoteFile: Identifiable, Equatable {
    public var id: String { url.absoluteString }
    public let name: String
    public let url: URL
    public let sizeBytes: Int64
    public let modifiedAt: Date?
}

public struct WebDAVTestResult: Equatable {
    public let success: Bool
    public let latencyMs: Int
    public let message: String
}

public enum WebDAVError: LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "WebDAV 服务器地址或目录无效"
        case .httpError(let code, let msg): return "WebDAV 错误 (HTTP \(code))：\(msg)"
        case .network(let msg): return "网络错误：\(msg)"
        }
    }
}

/// Native `URLSession` WebDAV client supporting `MKCOL`, `PUT`, `PROPFIND`, `GET`, and `DELETE`.
public enum WebDAVClient {

    public static func normalizedDirectoryURL(serverURL: String, remoteDirectory: String) -> URL? {
        var base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return nil }
        if !base.contains("://") {
            base = "https://" + base
        }
        guard var comps = URLComponents(string: base),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              comps.host != nil else {
            return nil
        }

        let cleanRemote = remoteDirectory
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/")
            .map { String($0) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }

        var baseParts = comps.path
            .split(separator: "/")
            .map { String($0) }
            .filter { !$0.isEmpty }
        baseParts.append(contentsOf: cleanRemote)

        comps.path = baseParts.isEmpty ? "/" : ("/" + baseParts.joined(separator: "/") + "/")
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    public static func remoteFileURL(serverURL: String, remoteDirectory: String, fileName: String) -> URL? {
        guard let dir = normalizedDirectoryURL(serverURL: serverURL, remoteDirectory: remoteDirectory) else {
            return nil
        }
        let safeName = (fileName as NSString).lastPathComponent
        guard !safeName.isEmpty, safeName != ".", safeName != ".." else { return nil }
        return dir.appendingPathComponent(safeName)
    }

    public static func shouldAutoBackup(config: WebDAVConfig, now: Date = Date()) -> Bool {
        guard config.autoBackupEnabled, config.isConfigured else { return false }
        guard let interval = config.autoFrequency.intervalSeconds else { return false }
        return (now.timeIntervalSince1970 - config.lastBackupTimestamp) >= interval
    }

    private static func makeRequest(url: URL, method: String, config: WebDAVConfig, timeout: TimeInterval = 20) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        if !config.username.isEmpty {
            let token = "\(config.username):\(config.password)"
            let b64 = Data(token.utf8).base64EncodedString()
            req.setValue("Basic \(b64)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private static func makeSession(timeout: TimeInterval = 20) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 30
        return URLSession(configuration: cfg)
    }

    public static func ensureDirectory(config: WebDAVConfig) async throws {
        guard var rootComps = URLComponents(string: {
            var s = config.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.contains("://") { s = "https://" + s }
            return s
        }()) else {
            throw WebDAVError.invalidURL
        }
        let baseParts = rootComps.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        let dirParts = config.remoteDirectory.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        let session = makeSession(timeout: 15)
        defer { session.invalidateAndCancel() }

        var current = baseParts
        for seg in dirParts {
            current.append(seg)
            rootComps.path = "/" + current.joined(separator: "/") + "/"
            guard let url = rootComps.url else { continue }
            let req = makeRequest(url: url, method: "MKCOL", config: config, timeout: 15)
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                // 201 Created, 405 Method Not Allowed (already exists), 301/302/409 ok to proceed
                if http.statusCode == 401 || http.statusCode == 403 {
                    throw WebDAVError.httpError(http.statusCode, "认证失败或无写入权限")
                }
            }
        }
    }

    public static func testConnection(config: WebDAVConfig) async -> WebDAVTestResult {
        guard let dirURL = normalizedDirectoryURL(serverURL: config.serverURL, remoteDirectory: config.remoteDirectory) else {
            return WebDAVTestResult(success: false, latencyMs: 0, message: "服务器地址或目录格式无效")
        }
        let start = Date()
        let session = makeSession(timeout: 15)
        defer { session.invalidateAndCancel() }
        do {
            try await ensureDirectory(config: config)
            var req = makeRequest(url: dirURL, method: "PROPFIND", config: config, timeout: 15)
            req.setValue("0", forHTTPHeaderField: "Depth")
            let (_, resp) = try await session.data(for: req)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            guard let http = resp as? HTTPURLResponse else {
                return WebDAVTestResult(success: false, latencyMs: ms, message: "无效响应")
            }
            if (200..<300).contains(http.statusCode) {
                return WebDAVTestResult(success: true, latencyMs: ms, message: "连接成功 · \(ms)ms · 目录可写")
            }
            return WebDAVTestResult(success: false, latencyMs: ms, message: "HTTP \(http.statusCode)")
        } catch {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return WebDAVTestResult(success: false, latencyMs: ms, message: error.localizedDescription)
        }
    }

    public static func listBackups(config: WebDAVConfig) async throws -> [WebDAVRemoteFile] {
        guard let dirURL = normalizedDirectoryURL(serverURL: config.serverURL, remoteDirectory: config.remoteDirectory) else {
            throw WebDAVError.invalidURL
        }
        let session = makeSession(timeout: 20)
        defer { session.invalidateAndCancel() }
        var req = makeRequest(url: dirURL, method: "PROPFIND", config: config, timeout: 20)
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let propBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <propfind xmlns="DAV:"><prop><displayname/><getcontentlength/><getlastmodified/><resourcetype/></prop></propfind>
        """
        req.httpBody = Data(propBody.utf8)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw WebDAVError.network("无效响应")
        }
        if http.statusCode == 404 {
            return []
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WebDAVError.httpError(http.statusCode, "无法列举目录")
        }
        return parsePropfindXML(data, baseURL: dirURL)
    }

    public static func uploadBackup(localFileURL: URL, fileName: String, config: WebDAVConfig) async throws {
        guard let targetURL = remoteFileURL(serverURL: config.serverURL, remoteDirectory: config.remoteDirectory, fileName: fileName) else {
            throw WebDAVError.invalidURL
        }
        try await ensureDirectory(config: config)
        let session = makeSession(timeout: 60)
        defer { session.invalidateAndCancel() }
        var req = makeRequest(url: targetURL, method: "PUT", config: config, timeout: 60)
        req.setValue("application/zip", forHTTPHeaderField: "Content-Type")
        let data = try Data(contentsOf: localFileURL)
        let (_, resp) = try await session.upload(for: req, from: data)
        guard let http = resp as? HTTPURLResponse else {
            throw WebDAVError.network("上传无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WebDAVError.httpError(http.statusCode, "上传失败")
        }
    }

    public static func downloadBackup(remoteFile: WebDAVRemoteFile, config: WebDAVConfig) async throws -> URL {
        let session = makeSession(timeout: 60)
        defer { session.invalidateAndCancel() }
        let req = makeRequest(url: remoteFile.url, method: "GET", config: config, timeout: 60)
        let (tempURL, resp) = try await session.download(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw WebDAVError.network("下载无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WebDAVError.httpError(http.statusCode, "下载失败")
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("wd_\(UUID().uuidString.prefix(6))_\(remoteFile.name)")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    public static func deleteBackup(remoteFile: WebDAVRemoteFile, config: WebDAVConfig) async throws {
        let session = makeSession(timeout: 20)
        defer { session.invalidateAndCancel() }
        let req = makeRequest(url: remoteFile.url, method: "DELETE", config: config, timeout: 20)
        let (_, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw WebDAVError.network("删除无响应")
        }
        guard (200..<300).contains(http.statusCode) || http.statusCode == 404 else {
            throw WebDAVError.httpError(http.statusCode, "删除失败")
        }
    }

    public static func pruneOldBackups(config: WebDAVConfig) async {
        let keep = max(1, config.retentionCount)
        guard let list = try? await listBackups(config: config), list.count > keep else { return }
        for stale in list.dropFirst(keep) {
            try? await deleteBackup(remoteFile: stale, config: config)
        }
    }

    // MARK: - PROPFIND XML Parser (namespace-agnostic)

    public static func parsePropfindXML(_ data: Data, baseURL: URL) -> [WebDAVRemoteFile] {
        let delegate = PropfindXMLDelegate(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.files.sorted { lhs, rhs in
            if let l = lhs.modifiedAt, let r = rhs.modifiedAt, l != r {
                return l > r
            }
            return lhs.name > rhs.name
        }
    }

    private final class PropfindXMLDelegate: NSObject, XMLParserDelegate {
        let baseURL: URL
        var files: [WebDAVRemoteFile] = []

        private var inResponse = false
        private var currentElement = ""
        private var currentText = ""
        private var href = ""
        private var contentLength: Int64 = 0
        private var lastModifiedStr = ""
        private var isCollection = false

        private static let httpDateFormatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            return f
        }()

        private static let isoFormatter = ISO8601DateFormatter()

        init(baseURL: URL) {
            self.baseURL = baseURL
        }

        private func localName(_ qName: String) -> String {
            if let idx = qName.lastIndex(of: ":") {
                return String(qName[qName.index(after: idx)...]).lowercased()
            }
            return qName.lowercased()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = localName(elementName)
            currentElement = name
            currentText = ""
            if name == "response" {
                inResponse = true
                href = ""
                contentLength = 0
                lastModifiedStr = ""
                isCollection = false
            } else if name == "collection" && inResponse {
                isCollection = true
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard inResponse else { return }
            currentText.append(string)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let name = localName(elementName)
            guard inResponse else { return }
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

            switch name {
            case "href":
                if href.isEmpty { href = trimmed }
            case "getcontentlength":
                if let val = Int64(trimmed) { contentLength = val }
            case "getlastmodified":
                if lastModifiedStr.isEmpty { lastModifiedStr = trimmed }
            case "response":
                inResponse = false
                finalizeResponse()
            default:
                break
            }
            currentElement = ""
            currentText = ""
        }

        private func finalizeResponse() {
            guard !isCollection, !href.isEmpty else { return }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }
            let decodedName = resolved.lastPathComponent.removingPercentEncoding ?? resolved.lastPathComponent
            guard decodedName.lowercased().hasSuffix(".zip") else { return }
            let date = Self.httpDateFormatter.date(from: lastModifiedStr) ?? Self.isoFormatter.date(from: lastModifiedStr)
            files.append(WebDAVRemoteFile(name: decodedName, url: resolved, sizeBytes: contentLength, modifiedAt: date))
        }
    }
}
