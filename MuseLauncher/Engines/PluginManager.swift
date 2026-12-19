import Foundation
import CryptoKit
import ZIPFoundation

/// Lightweight on-demand plugin manager matching upstream `PluginManager.java`.
/// Supports local `.zip` import & online catalog install with Zip Slip protection,
/// file/size caps, optional SHA-256 verification, atomic install, and isolated save data.
public final class PluginManager {
    public static let defaultCatalogURL = "https://raw.githubusercontent.com/seekstars306/muse-launcher-plugins/main/index.json"
    public static let maxZipFiles = 200
    public static let maxUncompressedBytes: Int64 = 25 * 1024 * 1024
    public static let maxDownloadZipBytes: Int64 = 20 * 1024 * 1024
    public static let maxManifestBytes = 64 * 1024

    public struct InstalledPlugin: Identifiable, Equatable {
        public var id: String { manifest.id }
        public let manifest: PluginManifest
        public let installDir: URL
        public let dataDir: URL
        public let installedAtMs: Int64
    }

    public struct CatalogEntry: Identifiable, Equatable, Codable {
        public let id: String
        public let name: String
        public let version: String
        public let description: String
        public let author: String
        public let downloadURL: String
        public let sha256: String
        public let sizeBytes: Int64
        public let platform: String

        enum CodingKeys: String, CodingKey {
            case id, name, version, description, author, downloadURL = "downloadUrl", sha256, sizeBytes, platform
        }
    }

    private let pluginsRoot: URL
    private let dataRoot: URL
    private let fm = FileManager.default

    public init(baseDir: URL = AccountsStore.appSupportDirectory()) {
        self.pluginsRoot = baseDir.appendingPathComponent("plugins", isDirectory: true)
        self.dataRoot = baseDir.appendingPathComponent("plugin_data", isDirectory: true)
    }

    public func listInstalled() -> [InstalledPlugin] {
        guard let entries = try? fm.contentsOfDirectory(at: pluginsRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var out: [InstalledPlugin] = []
        for dir in entries {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  data.count <= Self.maxManifestBytes,
                  let text = String(data: data, encoding: .utf8),
                  let manifest = try? PluginManifest.parse(json: text) else {
                continue
            }
            let attrs = try? fm.attributesOfItem(atPath: dir.path)
            let modDate = (attrs?[.modificationDate] as? Date) ?? Date()
            let dataDir = dataRoot.appendingPathComponent(manifest.id, isDirectory: true)
            out.append(InstalledPlugin(
                manifest: manifest,
                installDir: dir,
                dataDir: dataDir,
                installedAtMs: Int64(modDate.timeIntervalSince1970 * 1000)
            ))
        }
        return out.sorted { $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending }
    }

    public func findInstalled(id: String) -> InstalledPlugin? {
        listInstalled().first { $0.manifest.id == id }
    }

    public func storage(for pluginId: String) -> PluginStorage {
        PluginStorage(dataDir: dataRoot.appendingPathComponent(pluginId, isDirectory: true))
    }

    public func uninstall(id: String, deleteData: Bool) throws {
        guard PluginManifest.isValidId(id) else { return }
        let installDir = pluginsRoot.appendingPathComponent(id, isDirectory: true)
        if fm.fileExists(atPath: installDir.path) {
            try fm.removeItem(at: installDir)
        }
        if deleteData {
            let dataDir = dataRoot.appendingPathComponent(id, isDirectory: true)
            if fm.fileExists(atPath: dataDir.path) {
                try fm.removeItem(at: dataDir)
            }
        }
    }

    /// Installs a plugin from a local `.zip` file with strict safety checks & atomic swap.
    public func installFromZip(_ zipURL: URL, expectedSha256: String? = nil) throws -> InstalledPlugin {
        let zipData = try Data(contentsOf: zipURL)
        guard Int64(zipData.count) <= Self.maxDownloadZipBytes else {
            throw NSError(domain: "PluginManager", code: 10, userInfo: [NSLocalizedDescriptionKey: "Plugin ZIP exceeds 20 MB limit"])
        }
        if let expectedSha256, !expectedSha256.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let actual = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
            guard actual.lowercased() == expectedSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
                throw NSError(domain: "PluginManager", code: 11, userInfo: [NSLocalizedDescriptionKey: "SHA-256 verification failed"])
            }
        }

        try fm.createDirectory(at: pluginsRoot, withIntermediateDirectories: true)
        let stagingDir = pluginsRoot.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let archive = try Archive(url: zipURL, accessMode: .read)
        var fileCount = 0
        var totalBytes: Int64 = 0
        for entry in archive {
            let path = entry.path.replacingOccurrences(of: "\\", with: "/")
            if path.isEmpty || path.hasPrefix("/") || path.contains("..") || path.contains(":") {
                throw NSError(domain: "PluginManager", code: 12, userInfo: [NSLocalizedDescriptionKey: "Unsafe ZIP path detected"])
            }
            if entry.type == .directory {
                let targetDir = stagingDir.appendingPathComponent(path, isDirectory: true)
                try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                continue
            }
            fileCount += 1
            guard fileCount <= Self.maxZipFiles else {
                throw NSError(domain: "PluginManager", code: 13, userInfo: [NSLocalizedDescriptionKey: "Too many files in plugin ZIP"])
            }
            totalBytes += Int64(entry.uncompressedSize)
            guard totalBytes <= Self.maxUncompressedBytes else {
                throw NSError(domain: "PluginManager", code: 14, userInfo: [NSLocalizedDescriptionKey: "Plugin uncompressed size exceeds 25 MB"])
            }
            let destURL = stagingDir.appendingPathComponent(path)
            let parent = destURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            _ = try archive.extract(entry, to: destURL)
        }

        // Locate manifest.json either at root or inside a single top-level wrapper folder.
        var contentRoot = stagingDir
        let rootManifest = stagingDir.appendingPathComponent("manifest.json")
        if !fm.fileExists(atPath: rootManifest.path) {
            let children = (try? fm.contentsOfDirectory(at: stagingDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            if let nested = children.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }) {
                contentRoot = nested
            }
        }
        let manifestURL = contentRoot.appendingPathComponent("manifest.json")
        guard let mData = try? Data(contentsOf: manifestURL),
              mData.count <= Self.maxManifestBytes,
              let mText = String(data: mData, encoding: .utf8) else {
            throw NSError(domain: "PluginManager", code: 15, userInfo: [NSLocalizedDescriptionKey: "Missing manifest.json"])
        }
        let manifest = try PluginManifest.parse(json: mText)
        let entryURL = contentRoot.appendingPathComponent(manifest.entry)
        guard fm.fileExists(atPath: entryURL.path) else {
            throw NSError(domain: "PluginManager", code: 16, userInfo: [NSLocalizedDescriptionKey: "Missing entry file: \(manifest.entry)"])
        }

        let targetDir = pluginsRoot.appendingPathComponent(manifest.id, isDirectory: true)
        if fm.fileExists(atPath: targetDir.path) {
            try fm.removeItem(at: targetDir)
        }
        try fm.moveItem(at: contentRoot, to: targetDir)

        let dataDir = dataRoot.appendingPathComponent(manifest.id, isDirectory: true)
        return InstalledPlugin(
            manifest: manifest,
            installDir: targetDir,
            dataDir: dataDir,
            installedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    /// Fetches the online plugin catalog (proxy-first with automatic direct fallback).
    public static func fetchCatalog(catalogURL: String = defaultCatalogURL, proxy: String?, accountId: Int64? = nil) async throws -> [CatalogEntry] {
        guard let url = URL(string: catalogURL) else { return [] }
        let data = try await fetchDataProxyFirst(url: url, proxy: proxy, accountId: accountId, timeout: 12)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["plugins"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard let id = item["id"] as? String, PluginManifest.isValidId(id) else { return nil }
            let name = (item["name"] as? String) ?? id
            let version = (item["version"] as? String) ?? "1.0.0"
            let desc = (item["description"] as? String) ?? ""
            let author = (item["author"] as? String) ?? ""
            let dl = (item["downloadUrl"] as? String) ?? (item["url"] as? String) ?? ""
            guard !dl.isEmpty else { return nil }
            let sha = (item["sha256"] as? String) ?? ""
            let size = (item["sizeBytes"] as? NSNumber)?.int64Value ?? 0
            let platform = PluginManifest.normalizePlatform(item["platform"] as? String)
            return CatalogEntry(id: id, name: name, version: version, description: desc, author: author, downloadURL: dl, sha256: sha, sizeBytes: size, platform: platform)
        }
    }

    public func downloadAndInstall(entry: CatalogEntry, proxy: String?, accountId: Int64? = nil) async throws -> InstalledPlugin {
        guard let url = URL(string: entry.downloadURL) else {
            throw NSError(domain: "PluginManager", code: 17, userInfo: [NSLocalizedDescriptionKey: "Invalid plugin URL"])
        }
        let data = try await Self.fetchDataProxyFirst(url: url, proxy: proxy, accountId: accountId, timeout: 30)
        guard Int64(data.count) <= Self.maxDownloadZipBytes else {
            throw NSError(domain: "PluginManager", code: 10, userInfo: [NSLocalizedDescriptionKey: "Downloaded ZIP exceeds 20 MB"])
        }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("plugin-\(UUID().uuidString).zip")
        try data.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        return try installFromZip(tempURL, expectedSha256: entry.sha256.isEmpty ? nil : entry.sha256)
    }

    private static func fetchDataProxyFirst(url: URL, proxy: String?, accountId: Int64? = nil, timeout: TimeInterval) async throws -> Data {
        if let proxy, !proxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let proxied = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: timeout)
            defer { proxied.invalidateAndCancel() }
            if let (data, resp) = try? await proxied.data(from: url),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return data
            }
        }
        let direct = ProxyHelper.makeURLSession(proxy: nil, timeout: timeout)
        defer { direct.invalidateAndCancel() }
        let (data, resp) = try await direct.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "PluginManager", code: 18, userInfo: [NSLocalizedDescriptionKey: "HTTP download failed"])
        }
        return data
    }
}
