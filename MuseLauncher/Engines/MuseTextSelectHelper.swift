import Foundation

/// Injects the "自由选词" option into Muse's native long-press context menu
/// so users can freely select partial text inside a native iOS UITextView sheet.
public enum MuseTextSelectHelper {
    public static func loadScript() -> String? {
        ScriptResources.load("muse_text_select")
    }

    public static func buildInjectScript(chinese: Bool) -> String? {
        guard let script = loadScript() else {
            return nil
        }
        let lang = chinese ? "zh" : "en"
        return """
        window.__webmultiMuseTextSelectLang = '\(lang)';
        if (window.__webmultiMuseTextSelectInstalled !== true) {
          \(script)
        }
        """
    }
}
