import Foundation

/// Lightweight Simplified Chinese translator for `github.com`, inspired by `setube/github-chinese`.
public enum GitHubChineseHelper {
    public static func loadOverlayScript() -> String? {
        ScriptResources.load("github_chinese_lite")
    }

    public static func buildSyncScript(enabled: Bool) -> String {
        let lang = enabled ? "zh" : "en"
        return """
        (function(){
          try {
            window.__webmultiGitHubHansTargetLang = '\(lang)';
            if (typeof window.__webmultiGitHubSetLang === 'function') {
              window.__webmultiGitHubSetLang('\(lang)');
            }
          } catch (e) {}
        })();
        """
    }

    public static func buildInjectScript(enabled: Bool) -> String? {
        if !enabled {
            return buildSyncScript(enabled: false)
        }
        guard let overlayJS = loadOverlayScript() else {
            return nil
        }
        return """
        window.__webmultiGitHubHansTargetLang = 'zh';
        if (window.__webmultiGitHubHansInstalled === true) {
          \(buildSyncScript(enabled: true))
        } else {
          \(overlayJS)
        }
        """
    }
}
