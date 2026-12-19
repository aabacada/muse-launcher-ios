import Foundation

/// Plugin manifest model matching upstream `PluginManifest.java`.
public struct PluginManifest: Codable, Equatable, Identifiable {
    public static let supportedBridgeVersion = 1

    public let id: String
    public let name: String
    public let version: String
    public let description: String
    public let entry: String
    public let icon: String
    public let author: String
    public let bridgeVersion: Int
    public let permissions: [String]
    public let platform: String

    public init(
        id: String,
        name: String,
        version: String = "1.0.0",
        description: String = "",
        entry: String = "index.html",
        icon: String = "",
        author: String = "",
        bridgeVersion: Int = supportedBridgeVersion,
        permissions: [String] = [],
        platform: String = "all"
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.entry = entry
        self.icon = icon
        self.author = author
        self.bridgeVersion = bridgeVersion
        self.permissions = permissions
        self.platform = Self.normalizePlatform(platform)
    }

    public static func normalizePlatform(_ raw: String?) -> String {
        let s = (raw ?? "all").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch s {
        case "mobile", "phone", "ios", "android": return "mobile"
        case "desktop", "windows", "mac", "pc": return "desktop"
        default: return "all"
        }
    }

    public static func formatPlatformLabel(_ platform: String, zh: Bool) -> String {
        switch normalizePlatform(platform) {
        case "mobile": return zh ? "移动端" : "Mobile"
        case "desktop": return zh ? "桌面端" : "Desktop"
        default: return zh ? "全平台" : "All"
        }
    }

    public static func isValidId(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-_")
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    public static func isSafeRelativePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("\\"),
              !trimmed.contains(".."),
              !trimmed.contains(":") else {
            return false
        }
        return true
    }

    public static func parse(json: String) throws -> PluginManifest {
        guard let data = json.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw NSError(domain: "PluginManifest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid manifest JSON"])
        }
        let id = ((o["id"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isValidId(id) else {
            throw NSError(domain: "PluginManifest", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid plugin id: \(id)"])
        }
        let name = ((o["name"] as? String) ?? id).trimmingCharacters(in: .whitespacesAndNewlines)
        let version = ((o["version"] as? String) ?? "1.0.0").trimmingCharacters(in: .whitespacesAndNewlines)
        let description = (o["description"] as? String) ?? ""
        let entry = ((o["entry"] as? String) ?? "index.html").trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeRelativePath(entry) else {
            throw NSError(domain: "PluginManifest", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unsafe plugin entry path"])
        }
        let icon = (o["icon"] as? String) ?? ""
        let author = (o["author"] as? String) ?? ""
        let bridgeVersion = (o["bridgeVersion"] as? Int) ?? (o["bridge_version"] as? Int) ?? supportedBridgeVersion
        let perms = (o["permissions"] as? [String]) ?? []
        let platform = (o["platform"] as? String) ?? "all"
        return PluginManifest(
            id: id,
            name: name,
            version: version,
            description: description,
            entry: entry,
            icon: icon,
            author: author,
            bridgeVersion: bridgeVersion,
            permissions: perms,
            platform: platform
        )
    }
}
