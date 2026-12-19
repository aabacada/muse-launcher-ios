import Foundation
import ZIPFoundation

/// Cross-account local Shared Space store compatible with `manifest.json` v1 and `.musespace.zip`
/// shared across Android & Windows Muse Launcher. Member account sets are immutable after creation.
public final class SharedSpaceStore {
    public static let currentSchemaVersion = 1

    public struct ArtifactItem: Codable, Equatable, Identifiable {
        public let id: String
        public var fileName: String
        public var storedName: String
        public var mimeType: String
        public var kind: String // "file" | "image" | "video" | "note"
        public var sizeBytes: Int64
        public var sourceAccountId: Int64
        public var sourceAccountName: String
        public var summary: String
        public var createdAtMs: Int64
    }

    public struct WorkspaceManifest: Codable, Equatable, Identifiable {
        public var schemaVersion: Int = currentSchemaVersion
        public let id: String
        public var name: String
        public let boundAccountIds: [Int64]
        public let boundAccountNames: [String]
        public let createdAtMs: Int64
        public var updatedAtMs: Int64
        public var artifacts: [ArtifactItem]
    }

    private let rootDir: URL
    private let fm = FileManager.default

    public init(baseDir: URL = AccountsStore.appSupportDirectory()) {
        self.rootDir = baseDir.appendingPathComponent("shared_spaces", isDirectory: true)
        try? fm.createDirectory(at: rootDir, withIntermediateDirectories: true)
    }

    public func workspaceDir(id: String) -> URL {
        rootDir.appendingPathComponent(id, isDirectory: true)
    }

    public func listWorkspaces() -> [WorkspaceManifest] {
        guard let dirs = try? fm.contentsOfDirectory(at: rootDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        return dirs.compactMap { dir in
            let url = dir.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(WorkspaceManifest.self, from: data)
        }.sorted { $0.updatedAtMs > $1.updatedAtMs }
    }

    @discardableResult
    public func createWorkspace(name: String, boundAccounts: [(id: Int64, name: String)]) throws -> WorkspaceManifest {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let id = "ws_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased())"
        let manifest = WorkspaceManifest(
            schemaVersion: Self.currentSchemaVersion,
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "共享项目" : name,
            boundAccountIds: boundAccounts.map(\.id),
            boundAccountNames: boundAccounts.map(\.name),
            createdAtMs: now,
            updatedAtMs: now,
            artifacts: []
        )
        let dir = workspaceDir(id: id)
        try fm.createDirectory(at: dir.appendingPathComponent("files", isDirectory: true), withIntermediateDirectories: true)
        try saveManifest(manifest)
        return manifest
    }

    public func deleteWorkspace(id: String) throws {
        let dir = workspaceDir(id: id)
        if fm.fileExists(atPath: dir.path) {
            try fm.removeItem(at: dir)
        }
    }

    @discardableResult
    public func addNote(workspaceId: String, title: String, content: String, sourceAccountId: Int64, sourceAccountName: String) throws -> ArtifactItem {
        let safeName = sanitizeFileName(title.isEmpty ? "note.md" : (title.hasSuffix(".md") ? title : "\(title).md"))
        let data = Data(content.utf8)
        return try addArtifact(workspaceId: workspaceId, fileName: safeName, data: data, mimeType: "text/markdown", kind: "note", sourceAccountId: sourceAccountId, sourceAccountName: sourceAccountName, summary: String(content.prefix(120)))
    }

    @discardableResult
    public func addArtifact(
        workspaceId: String,
        fileName: String,
        data: Data,
        mimeType: String,
        kind: String,
        sourceAccountId: Int64,
        sourceAccountName: String,
        summary: String = ""
    ) throws -> ArtifactItem {
        var manifest = try loadManifest(workspaceId: workspaceId)
        let artId = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let safeName = sanitizeFileName(fileName)
        let storedName = "\(artId)_\(safeName)"
        let filesDir = workspaceDir(id: workspaceId).appendingPathComponent("files", isDirectory: true)
        try fm.createDirectory(at: filesDir, withIntermediateDirectories: true)
        try data.write(to: filesDir.appendingPathComponent(storedName), options: .atomic)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let item = ArtifactItem(
            id: String(artId),
            fileName: safeName,
            storedName: storedName,
            mimeType: mimeType,
            kind: kind,
            sizeBytes: Int64(data.count),
            sourceAccountId: sourceAccountId,
            sourceAccountName: sourceAccountName,
            summary: summary,
            createdAtMs: now
        )
        manifest.artifacts.insert(item, at: 0)
        manifest.updatedAtMs = now
        try saveManifest(manifest)
        return item
    }

    public func artifactURL(workspaceId: String, item: ArtifactItem) -> URL {
        workspaceDir(id: workspaceId).appendingPathComponent("files", isDirectory: true).appendingPathComponent(item.storedName)
    }

    public func exportZip(workspaceId: String) throws -> URL {
        let dir = workspaceDir(id: workspaceId)
        let manifest = try loadManifest(workspaceId: workspaceId)
        let outURL = fm.temporaryDirectory.appendingPathComponent("\(sanitizeFileName(manifest.name)).musespace.zip")
        try? fm.removeItem(at: outURL)
        try fm.zipItem(at: dir, to: outURL, shouldKeepParent: false)
        return outURL
    }

    @discardableResult
    public func importZip(_ zipURL: URL) throws -> WorkspaceManifest {
        let staging = fm.temporaryDirectory.appendingPathComponent("ws_import_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let archive = try Archive(url: zipURL, accessMode: .read)
        for entry in archive {
            let p = entry.path.replacingOccurrences(of: "\\", with: "/")
            if p.hasPrefix("/") || p.contains("..") || p.contains(":") {
                throw NSError(domain: "SharedSpaceStore", code: 20, userInfo: [NSLocalizedDescriptionKey: "Unsafe archive path"])
            }
            let dest = staging.appendingPathComponent(p)
            if entry.type == .directory {
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try archive.extract(entry, to: dest)
            }
        }
        let manifestURL = staging.appendingPathComponent("manifest.json")
        guard let mData = try? Data(contentsOf: manifestURL) else {
            throw NSError(domain: "SharedSpaceStore", code: 21, userInfo: [NSLocalizedDescriptionKey: "Missing manifest.json"])
        }
        let manifest = try JSONDecoder().decode(WorkspaceManifest.self, from: mData)
        let destDir = workspaceDir(id: manifest.id)
        if fm.fileExists(atPath: destDir.path) {
            try fm.removeItem(at: destDir)
        }
        try fm.moveItem(at: staging, to: destDir)
        return manifest
    }

    public func loadManifest(workspaceId: String) throws -> WorkspaceManifest {
        let url = workspaceDir(id: workspaceId).appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(WorkspaceManifest.self, from: data)
    }

    private func saveManifest(_ manifest: WorkspaceManifest) throws {
        let url = workspaceDir(id: manifest.id).appendingPathComponent("manifest.json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        let data = try enc.encode(manifest)
        try data.write(to: url, options: .atomic)
    }

    private func sanitizeFileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "file.bin" : cleaned
    }
}
