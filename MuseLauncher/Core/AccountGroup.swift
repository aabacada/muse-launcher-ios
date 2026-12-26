import Foundation

/// Folder-style group for organizing multiple accounts inside the left rail.
public struct AccountGroup: Identifiable, Codable, Equatable, Hashable {
    public let id: String
    public var name: String
    /// Optional 1–2 chars or Emoji shown on the collapsed rail tile.
    public var icon: String

    public init(id: String = UUID().uuidString, name: String, icon: String = "") {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.icon = icon.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var displayBadge: String {
        let trimmedIcon = icon.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedIcon.isEmpty {
            return String(trimmedIcon.prefix(2))
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            return String(trimmedName.prefix(2))
        }
        return "组"
    }
}
