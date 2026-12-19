import AppIntents
import Foundation

/// Apple Shortcuts / Spotlight intent replacing Android home-screen pinned shortcuts.
public struct OpenMuseAccountIntent: AppIntent {
    public static var title: LocalizedStringResource = "Open Muse Account"
    public static var description = IntentDescription("Opens a specific isolated account in Muse Launcher.")
    public static var openAppWhenRun: Bool = true

    @Parameter(title: "Account ID")
    public var accountId: Int

    @Parameter(title: "Fullscreen", default: true)
    public var fullscreen: Bool

    public init() {}

    public func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(
            name: .openMuseAccountShortcut,
            object: nil,
            userInfo: ["accountId": Int64(accountId), "fullscreen": fullscreen]
        )
        return .result()
    }
}

public extension Notification.Name {
    static let openMuseAccountShortcut = Notification.Name("com.aabacada.muselauncher.openAccountShortcut")
}
