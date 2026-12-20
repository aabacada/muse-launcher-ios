import Foundation

/// Helper wrapping the bundled `yuexps/Antigravity-Hans` DOM translation overlay
/// with optional online dictionary updates cached under Application Support.
public enum AntigravityHansHelper {
    public static let upstreamOverlayURL = "https://raw.githubusercontent.com/yuexps/Antigravity-Hans/main/resources/antigravity-hans-overlay.js"
    public static let cacheFileName = "antigravity_hans_overlay_cached.js"

    public enum UpdateError: LocalizedError {
        case invalidURL
        case invalidHTTPResponse
        case httpStatus(Int)
        case invalidPayload

        public var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid Antigravity-Hans URL"
            case .invalidHTTPResponse:
                return "Invalid server response"
            case .httpStatus(let code):
                return "HTTP \(code)"
            case .invalidPayload:
                return "Downloaded translation script failed validation"
            }
        }
    }

    public static func cachedOverlayFileURL() -> URL {
        AccountsStore.appSupportDirectory().appendingPathComponent(cacheFileName)
    }

    public static func hasCachedUpdate() -> Bool {
        let url = cachedOverlayFileURL()
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return false
        }
        return size.intValue > 0
    }

    public static func clearCachedUpdate() {
        try? FileManager.default.removeItem(at: cachedOverlayFileURL())
    }

    public static func isValidOverlayScript(_ text: String) -> Bool {
        text.count >= 50_000
            && text.contains("__antigravityZhPatchInstalled")
            && text.contains("__antigravityZhSetLang")
    }

    public static func loadOverlayScript() -> String? {
        let cachedURL = cachedOverlayFileURL()
        if let cached = try? String(contentsOf: cachedURL, encoding: .utf8),
           isValidOverlayScript(cached) {
            return cached
        }
        return ScriptResources.load("antigravity_hans_overlay")
    }

    public static func extractFingerprint(from script: String?) -> String? {
        guard let script, !script.isEmpty else { return nil }
        guard let regex = try? NSRegularExpression(pattern: "app-[0-9A-Za-z._-]+", options: []) else {
            return nil
        }
        let range = NSRange(script.startIndex..<script.endIndex, in: script)
        guard let match = regex.firstMatch(in: script, options: [], range: range),
              let swiftRange = Range(match.range, in: script) else {
            return nil
        }
        return String(script[swiftRange])
    }

    public static func currentVersionLabel() -> String {
        extractFingerprint(from: loadOverlayScript()) ?? "bundled"
    }

    public static func buildHideDesktopUIScript() -> String {
        """
        (function(){
          try {
            var id = 'webmulti-hide-hans-ui';
            if (document.getElementById(id)) return;
            var style = document.createElement('style');
            style.id = id;
            style.textContent = '[data-agy-hans-ui],[data-hans-titlebar],#agy-hans-tooltip{display:none!important;pointer-events:none!important;}';
            var parent = document.head || document.documentElement;
            if (parent) parent.appendChild(style);
          } catch (e) {}
        })();
        """
    }

    public static func buildSyncPreferencesScript(enabled: Bool, keepEnglishLabels: Bool) -> String {
        let langVal = enabled ? "zh" : "en"
        let labelsVal = keepEnglishLabels ? "1" : "0"
        return """
        (function(){
          try {
            window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
            window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
            if (typeof window.__antigravityZhSetLang === 'function') {
              window.__antigravityZhSetLang('\(langVal)');
            }
            window.dispatchEvent(new StorageEvent('storage', {
              key: 'antigravityHansEnglishLabels',
              newValue: '\(labelsVal)'
            }));
          } catch (e) {}
        })();
        """
    }

    public static func buildInjectScript(
        enabled: Bool,
        keepEnglishLabels: Bool,
        forceReinstall: Bool = false
    ) -> String? {
        if !enabled && !forceReinstall {
            return """
            \(buildHideDesktopUIScript())
            \(buildSyncPreferencesScript(enabled: false, keepEnglishLabels: keepEnglishLabels))
            """
        }

        guard let overlayJS = loadOverlayScript(), isValidOverlayScript(overlayJS) else {
            return nil
        }

        let langVal = enabled ? "zh" : "en"
        let labelsVal = keepEnglishLabels ? "1" : "0"
        let hideUI = buildHideDesktopUIScript()

        if forceReinstall {
            return """
            (function(){
              try {
                window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
                window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
                window.__antigravityZhPatchRequestedFingerprint = 'webmulti-' + Date.now();
              } catch (e) {}
            })();
            \(hideUI)
            \(overlayJS)
            """
        }

        return """
        (function(){
          try {
            window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
            window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
          } catch (e) {}
        })();
        \(hideUI)
        if (window.__antigravityZhPatchInstalled === true) {
          \(buildSyncPreferencesScript(enabled: enabled, keepEnglishLabels: keepEnglishLabels))
        } else {
          \(overlayJS)
        }
        """
    }

    public static func updateFromGitHub(proxy: String?, accountId: Int64?) async throws -> String {
        guard let url = URL(string: upstreamOverlayURL) else {
            throw UpdateError.invalidURL
        }
        let session = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 30)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidHTTPResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdateError.httpStatus(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8),
              isValidOverlayScript(text) else {
            throw UpdateError.invalidPayload
        }
        try Data(text.utf8).write(to: cachedOverlayFileURL(), options: .atomic)
        return extractFingerprint(from: text) ?? "latest"
    }
}
