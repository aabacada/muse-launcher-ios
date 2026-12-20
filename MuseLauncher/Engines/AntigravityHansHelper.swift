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

    /// Detects Material Symbols / Google Symbols / icon font elements so ligatures like
    /// `feedback` or `info` are never translated into truncated Chinese characters (`反` / `说`).
    public static func buildIconFontGuardScript() -> String {
        """
        (function(){
          if (typeof window.__webmultiIsIconFontNode === 'function') return;
          var ICON_CLS = '.material-icons,.material-icons-outlined,.material-icons-round,.material-icons-sharp,.material-icons-two-tone,.material-symbols,.material-symbols-outlined,.material-symbols-rounded,.material-symbols-sharp,.google-symbols,.google-material-icons,[class*="material-symbols"],[class*="material-icons"],[class*="google-symbols"],[class*="codicon"],mat-icon,mwc-icon,md-icon,google-icon';
          var ICON_FONT_RE = /material\\s*(?:symbols|icons)|google\\s*(?:symbols|material\\s*icons)|symbols\\s*(?:outlined|rounded|sharp)|codicon|icomoon|font\\s*awesome|fontawesome/i;
          window.__webmultiIsIconFontNode = function(node) {
            try {
              var el = node && node.nodeType === 1 ? node : (node && node.parentElement);
              if (!el) return false;
              if (el.closest && el.closest(ICON_CLS)) return true;
              if (typeof window.getComputedStyle === 'function') {
                var ff = window.getComputedStyle(el).fontFamily || '';
                if (ff && ICON_FONT_RE.test(ff)) return true;
              }
            } catch (e) {}
            return false;
          };
        })();
        """
    }

    /// Patches the overlay engine's `shouldSkipSubtree` hook at injection time so both
    /// bundled and online-updated dictionaries skip icon font ligature nodes.
    public static func patchOverlayForWeb(_ overlayJS: String) -> String {
        let marker = "function shouldSkipSubtree(node) {"
        guard let range = overlayJS.range(of: marker) else {
            return overlayJS
        }
        let replacement = marker + "\n  if (window.__webmultiIsIconFontNode && window.__webmultiIsIconFontNode(node)) return true;"
        return overlayJS.replacingCharacters(in: range, with: replacement)
    }

    /// Supplies Chinese translations for Antigravity Web feedback modal strings not yet
    /// covered by the upstream desktop dictionary.
    public static func buildWebCustomTranslationsScript() -> String {
        """
        (function(){
          try {
            var extras = [
              ['Send feedback', '发送反馈'],
              ["What's the issue?", '遇到了什么问题？'],
              ['Tell us more', '请详细说明'],
              ['We may email you for more information or updates', '我们可能会通过电子邮件与您联系，以获取更多信息或同步进展'],
              ['A diagnostics file will be attached with page logs. To include agent details, open the conversation before sending feedback.', '提交时将附带包含页面日志的诊断文件。如需包含智能体详情，请先打开对应对话再发送反馈。'],
              ['Bug report', '问题反馈'],
              ['Feature request', '功能建议'],
              ['General feedback', '一般反馈'],
              ['All conversations', '全部对话']
            ];
            var cur = Array.isArray(window.__antigravityZhCustom) ? window.__antigravityZhCustom : [];
            var seen = {};
            for (var i = 0; i < cur.length; i++) {
              if (Array.isArray(cur[i])) {
                seen[String(cur[i][0] || '').trim().toLowerCase()] = true;
              }
            }
            var merged = cur.slice();
            for (var j = 0; j < extras.length; j++) {
              var k = extras[j][0].trim().toLowerCase();
              if (!seen[k]) {
                seen[k] = true;
                merged.push(extras[j]);
              }
            }
            window.__antigravityZhCustom = merged;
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
        let iconGuard = buildIconFontGuardScript()
        let customTranslations = buildWebCustomTranslationsScript()
        let hideUI = buildHideDesktopUIScript()

        if !enabled && !forceReinstall {
            return """
            \(hideUI)
            \(buildSyncPreferencesScript(enabled: false, keepEnglishLabels: keepEnglishLabels))
            """
        }

        guard let overlayJS = loadOverlayScript(), isValidOverlayScript(overlayJS) else {
            return nil
        }

        let patchedOverlay = patchOverlayForWeb(overlayJS)
        let langVal = enabled ? "zh" : "en"
        let labelsVal = keepEnglishLabels ? "1" : "0"

        if forceReinstall {
            return """
            \(iconGuard)
            \(customTranslations)
            (function(){
              try {
                window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
                window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
                window.__antigravityZhPatchRequestedFingerprint = 'webmulti-' + Date.now();
              } catch (e) {}
            })();
            \(hideUI)
            \(patchedOverlay)
            """
        }

        return """
        \(iconGuard)
        \(customTranslations)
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
          \(patchedOverlay)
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
