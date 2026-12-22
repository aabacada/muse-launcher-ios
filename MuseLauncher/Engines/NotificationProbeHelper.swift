import Foundation

/// Detects unread notifications or new replies on background isolated account WebViews
/// so the left navigation rail can switch the account's bottom-right status dot to a breathing yellow dot.
public enum NotificationProbeHelper {

    /// Extracts a leading unread count or dot indicator from a page `<title>`.
    /// Examples: "(3) Home / X" -> 3, "[2] Inbox" -> 2, "（1）新消息" -> 1, "• Muse" -> 1.
    public static func extractTitleUnreadCount(_ title: String?) -> Int {
        guard let title else { return 0 }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }

        let patterns = [
            "^\\((\\d+)\\)",
            "^\\[(\\d+)\\]",
            "^（(\\d+)）"
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: []),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
               let numRange = Range(match.range(at: 1), in: trimmed),
               let count = Int(trimmed[numRange]) {
                return max(0, count)
            }
        }

        if trimmed.hasPrefix("• ") || trimmed.hasPrefix("● ") || trimmed.hasPrefix("🔴") || trimmed.hasPrefix("🟡") {
            return 1
        }
        return 0
    }

    /// JavaScript shim exposing `window.MuseNotify` and hooking `window.Notification`
    /// so web notifications trigger native yellow-dot reminders on background tabs.
    public static func buildWebNotificationHookScript() -> String {
        """
        window.MuseNotify = {
          onNotify: function(reason, detail) {
            post('MuseNotify', { reason: String(reason || 'web'), detail: String(detail || '') });
          }
        };
        try {
          var OrigNotification = window.Notification;
          function WrappedNotification(title, options) {
            try { window.MuseNotify.onNotify('web_notification', title || ''); } catch (e) {}
            if (typeof OrigNotification === 'function') {
              try { return new OrigNotification(title, options); } catch (e) {}
            }
            return { close: function() {} };
          }
          WrappedNotification.permission = 'granted';
          WrappedNotification.requestPermission = function(cb) {
            if (typeof cb === 'function') { try { cb('granted'); } catch (e) {} }
            return Promise.resolve('granted');
          };
          if (OrigNotification && OrigNotification.prototype) {
            WrappedNotification.prototype = OrigNotification.prototype;
          }
          window.Notification = WrappedNotification;
        } catch (e) {}
        """
    }

    /// Returns a lightweight, site-specific DOM unread/reply probe script, or `nil`
    /// for Muse (handled natively by `task_probe_core.js`) and generic sites
    /// (already covered by `window.Notification` hook + title unread count KVO).
    public static func buildDomBadgeProbeScript(for url: String) -> String? {
        if MuseUrlHelper.isXPage(url) {
            return """
            (function(){
              if (window.__webmultiNotifyProbeInstalled === 'x') return;
              window.__webmultiNotifyProbeInstalled = 'x';
              var lastTotal = null;
              function readCount(sel) {
                var el = document.querySelector(sel);
                if (!el) return 0;
                var aria = el.getAttribute('aria-label') || '';
                var m = aria.match(/(\\d+)\\s*(?:unread|未读)/i);
                if (m) return Number(m[1]) || 0;
                var badge = el.querySelector('[aria-live="polite"], div[dir="ltr"]');
                if (badge) {
                  var n = Number((badge.textContent || '').trim());
                  if (Number.isFinite(n) && n > 0) return n;
                }
                return 0;
              }
              setInterval(function(){
                try {
                  var total = readCount('[data-testid="AppTabBar_Notifications_Link"]')
                    + readCount('[data-testid="AppTabBar_DirectMessage_Link"]');
                  if (lastTotal !== null && total > lastTotal) {
                    if (window.MuseNotify && typeof window.MuseNotify.onNotify === 'function') {
                      window.MuseNotify.onNotify('x_unread', String(total));
                    }
                  }
                  lastTotal = total;
                } catch (e) {}
              }, 3000);
            })();
            """
        }

        if MuseUrlHelper.isGitHubPage(url) {
            return """
            (function(){
              if (window.__webmultiNotifyProbeInstalled === 'github') return;
              window.__webmultiNotifyProbeInstalled = 'github';
              var lastUnread = null;
              setInterval(function(){
                try {
                  var hasUnread = !!document.querySelector('.mail-status.unread');
                  if (lastUnread === false && hasUnread) {
                    if (window.MuseNotify && typeof window.MuseNotify.onNotify === 'function') {
                      window.MuseNotify.onNotify('github_unread', '1');
                    }
                  }
                  lastUnread = hasUnread;
                } catch (e) {}
              }, 4000);
            })();
            """
        }

        if MuseUrlHelper.isAntigravityPage(url) {
            return """
            (function(){
              if (window.__webmultiNotifyProbeInstalled === 'antigravity') return;
              window.__webmultiNotifyProbeInstalled = 'antigravity';
              var mountedAt = Date.now();
              var settleTimer = null;
              var lastLen = 0;
              var SEL = '[aria-label="Agent response"],[aria-label="智能体回复"],[data-markdown-root]';
              function measureLen() {
                var nodes = document.querySelectorAll(SEL);
                var len = 0;
                for (var i = 0; i < nodes.length; i++) {
                  len += (nodes[i].textContent || '').length;
                }
                return len;
              }
              lastLen = measureLen();
              if (typeof MutationObserver === 'function') {
                var obs = new MutationObserver(function(){
                  if (Date.now() - mountedAt < 4000) {
                    lastLen = measureLen();
                    return;
                  }
                  if (settleTimer) clearTimeout(settleTimer);
                  settleTimer = setTimeout(function(){
                    try {
                      var curLen = measureLen();
                      if (curLen > lastLen + 20) {
                        if (window.MuseNotify && typeof window.MuseNotify.onNotify === 'function') {
                          window.MuseNotify.onNotify('antigravity_reply', '');
                        }
                      }
                      lastLen = curLen;
                    } catch (e) {}
                  }, 2500);
                });
                var root = document.documentElement || document.body;
                if (root) obs.observe(root, { childList: true, subtree: true, characterData: true });
              }
            })();
            """
        }

        return nil
    }
}
