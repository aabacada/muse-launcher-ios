import Foundation

/// Injects the mid-screen swipe-right-to-go-back gesture script for `x.com`.
public enum XSwipeBackHelper {
    public static func loadScript() -> String? {
        ScriptResources.load("x_swipe_back")
    }

    public static func buildSyncScript(enabled: Bool) -> String {
        "window.__webmultiXSwipeBackEnabled = \(enabled ? "true" : "false");"
    }

    public static func buildInjectScript(enabled: Bool) -> String? {
        if !enabled {
            return buildSyncScript(enabled: false)
        }
        guard let script = loadScript() else {
            return nil
        }
        return """
        window.__webmultiXSwipeBackEnabled = true;
        if (window.__webmultiXSwipeBackInstalled !== true) {
          \(script)
        }
        """
    }
}
