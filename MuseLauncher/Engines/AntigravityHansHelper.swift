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

    /// Keeps the top-bar "Send Feedback" button untranslated and icon-only (no text squeezing narrow mobile bars).
    public static func buildFeedbackIconOnlyScript() -> String {
        """
        (function(){
          try {
            var styleId = 'webmulti-agy-feedback-style';
            if (!document.getElementById(styleId)) {
              var st = document.createElement('style');
              st.id = styleId;
              st.textContent =
                '[data-webmulti-fb-label="1"]{display:none!important;}' +
                '[data-webmulti-fb-btn="1"]{gap:0!important;padding-left:6px!important;padding-right:6px!important;min-width:auto!important;}' +
                '[data-webmulti-fb-direct="1"]{font-size:0!important;line-height:0!important;gap:0!important;padding-left:6px!important;padding-right:6px!important;min-width:auto!important;}' +
                '[data-webmulti-fb-direct="1"] svg,[data-webmulti-fb-direct="1"] img{font-size:16px!important;}';
              var parent = document.head || document.documentElement;
              if (parent) parent.appendChild(st);
            }

            if (window.__webmultiAgyFeedbackInstalled === true) return;
            window.__webmultiAgyFeedbackInstalled = true;

            var FB_RE = /^(?:send\\s*feedback|发送反馈)$/i;
            var ICON_SEL = 'svg,img,[class*="icon"],[class*="symbol"],.material-icons,.material-symbols-outlined,.google-symbols';
            var TOPBAR_SEL = 'header,nav,[class*="titlebar"],[class*="topbar"],[class*="header"]';

            function isTopBar(el) {
              if (el.closest && el.closest(TOPBAR_SEL)) return true;
              try {
                var r = el.getBoundingClientRect();
                return r && r.height > 0 && r.top >= 0 && r.top < 110;
              } catch (e) {
                return false;
              }
            }

            function scanFeedbackButtons() {
              try {
                var nodes = document.querySelectorAll('button,a,[role="button"]');
                for (var i = 0; i < nodes.length; i++) {
                  var el = nodes[i];
                  if (!isTopBar(el)) continue;
                  var hasIcon = el.querySelector && el.querySelector(ICON_SEL);
                  if (!hasIcon) continue;
                  var fullText = (el.textContent || '').trim();
                  if (!FB_RE.test(fullText)) continue;

                  el.setAttribute('data-webmulti-fb-btn', '1');
                  var curAria = (el.getAttribute('aria-label') || '').trim();
                  if (!curAria || FB_RE.test(curAria)) el.setAttribute('aria-label', 'Send Feedback');
                  var curTitle = (el.getAttribute('title') || '').trim();
                  if (!curTitle || FB_RE.test(curTitle)) el.setAttribute('title', 'Send Feedback');

                  var hasDirectText = false;
                  var kids = el.childNodes || [];
                  for (var j = 0; j < kids.length; j++) {
                    var ch = kids[j];
                    if (ch.nodeType === 3) {
                      var t = (ch.nodeValue || '').trim();
                      if (t && FB_RE.test(t)) hasDirectText = true;
                    } else if (ch.nodeType === 1) {
                      var kt = (ch.textContent || '').trim();
                      var chHasIcon = (ch.matches && ch.matches(ICON_SEL)) || (ch.querySelector && ch.querySelector(ICON_SEL));
                      if (!chHasIcon && kt && FB_RE.test(kt)) {
                        ch.setAttribute('data-webmulti-fb-label', '1');
                      }
                    }
                  }
                  if (hasDirectText) {
                    el.setAttribute('data-webmulti-fb-direct', '1');
                  }
                }
              } catch (e) {}
            }

            var scheduled = false;
            function scheduleScan() {
              if (scheduled) return;
              scheduled = true;
              setTimeout(function() {
                scheduled = false;
                scanFeedbackButtons();
              }, 80);
            }

            scanFeedbackButtons();
            if (typeof MutationObserver === 'function') {
              var obs = new MutationObserver(scheduleScan);
              var target = document.documentElement || document.body;
              if (target) obs.observe(target, { childList: true, subtree: true, characterData: true });
            }
          } catch (e) {}
        })();
        """
    }

    private static func buildCustomKeepListScript() -> String {
        """
        (function(){
          try {
            var keep = [['Send Feedback', '']];
            var cur = Array.isArray(window.__antigravityZhCustom) ? window.__antigravityZhCustom : [];
            var has = false;
            for (var i = 0; i < cur.length; i++) {
              if (Array.isArray(cur[i]) && String(cur[i][0] || '').trim().toLowerCase() === 'send feedback') {
                has = true;
                break;
              }
            }
            if (!has) window.__antigravityZhCustom = cur.concat(keep);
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
        let feedbackIconOnly = buildFeedbackIconOnlyScript()
        let customKeepList = buildCustomKeepListScript()

        if !enabled && !forceReinstall {
            return """
            \(customKeepList)
            \(buildHideDesktopUIScript())
            \(feedbackIconOnly)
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
            \(customKeepList)
            (function(){
              try {
                window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
                window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
                window.__antigravityZhPatchRequestedFingerprint = 'webmulti-' + Date.now();
              } catch (e) {}
            })();
            \(hideUI)
            \(feedbackIconOnly)
            \(overlayJS)
            """
        }

        return """
        \(customKeepList)
        (function(){
          try {
            window.localStorage && window.localStorage.setItem('antigravityHansLang', '\(langVal)');
            window.localStorage && window.localStorage.setItem('antigravityHansEnglishLabels', '\(labelsVal)');
          } catch (e) {}
        })();
        \(hideUI)
        \(feedbackIconOnly)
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
