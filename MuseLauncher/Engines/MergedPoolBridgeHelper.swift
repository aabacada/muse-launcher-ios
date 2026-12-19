import Foundation

/// Merged pool JS bridge builder matching upstream `MergedPoolBridgeHelper.java` (v1.8.1-sidechat).
public enum MergedPoolBridgeHelper {
    public static let bridgeVersion = "1.8.1-sidechat"
    public static let newThreadURL = "https://muse.ai/thread/new"

    public struct ParsedPoolEvent: Equatable {
        public let type: String
        public let raw: [String: Any]

        public static func == (lhs: ParsedPoolEvent, rhs: ParsedPoolEvent) -> Bool {
            lhs.type == rhs.type
        }
    }

    public static func parsePoolEvent(_ json: String?) -> ParsedPoolEvent? {
        guard let json, let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let type = (obj["type"] as? String) ?? ""
        guard !type.isEmpty else { return nil }
        return ParsedPoolEvent(type: type, raw: obj)
    }

    public static func buildEarlyNetworkSpyScript() -> String {
        ScriptResources.load("pool_early_spy") ?? ""
    }

    public static func buildStartBridgeScript(poolId: String, poolName: String, accountId: Int64) -> String {
        guard let template = ScriptResources.load("pool_bridge_start") else { return "" }
        return template
            .replacingOccurrences(of: "__POOL_ID_JSON__", with: ScriptResources.jsonQuote(poolId))
            .replacingOccurrences(of: "__POOL_NAME_JSON__", with: ScriptResources.jsonQuote(poolName))
            .replacingOccurrences(of: "__ACCOUNT_ID__", with: String(accountId))
    }

    public static func buildStopScript() -> String {
        "(function(){try{if(window.__musePoolBridge&&window.__musePoolBridge.stop){window.__musePoolBridge.stop();}}catch(e){}})();"
    }

    public static func buildSetQuotaGuardScript(mode: String) -> String {
        let jsMode = ScriptResources.jsonQuote(mode)
        return "(function(){try{if(window.__musePoolBridge&&window.__musePoolBridge.setQuotaGuard){window.__musePoolBridge.setQuotaGuard(\(jsMode));}}catch(e){}})();"
    }

    public static func buildProbeQuotaScript(force: Bool) -> String {
        "(function(){try{if(window.__musePoolBridge&&window.__musePoolBridge.probeQuota){window.__musePoolBridge.probeQuota(\(force ? "true" : "false"));}}catch(e){}})();"
    }

    public static func buildExtractHandoffSnapshotScript(
        token: String,
        maxVideoBytes: Int64 = 250 * 1024 * 1024,
        maxImageBytes: Int64 = 20 * 1024 * 1024
    ) -> String {
        guard let template = ScriptResources.load("pool_extract_snapshot") else { return "" }
        return template
            .replacingOccurrences(of: "__TOKEN_JSON__", with: ScriptResources.jsonQuote(token))
            .replacingOccurrences(of: "__MAX_VIDEO_BYTES__", with: String(maxVideoBytes))
            .replacingOccurrences(of: "__MAX_IMAGE_BYTES__", with: String(maxImageBytes))
    }

    public static func buildAttachFilesViaLoopbackScript(
        baseURL: String,
        token: String,
        files: [(name: String, mime: String)],
        revealToken: String,
        autoSend: Bool
    ) -> String {
        let meta = files.enumerated().map { idx, f -> [String: Any] in
            [
                "url": "\(baseURL)/ephemeral/\(token)/\(idx)",
                "name": f.name,
                "mime": f.mime
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: meta, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        let jsTok = ScriptResources.jsonQuote(token)
        let jsReveal = ScriptResources.jsonQuote(revealToken)
        return """
        (async function(){
          var items = \(json);
          try {
            var dt = new DataTransfer();
            for (var i = 0; i < items.length; i++) {
              var r = await fetch(items[i].url, { cache: 'no-store' });
              if (!r.ok) continue;
              var blob = await r.blob();
              dt.items.add(new File([blob], items[i].name, { type: items[i].mime || blob.type || 'application/octet-stream' }));
            }
            var inputs = Array.from(document.querySelectorAll('input[type="file"]'));
            var target = inputs.find(function(x){ return !x.disabled; }) || inputs[0];
            if (target && dt.files.length > 0) {
              target.files = dt.files;
              target.dispatchEvent(new Event('change', { bubbles: true }));
            }
            try { if (window.MusePool && window.MusePool.onHandoffStreamConsumed) window.MusePool.onHandoffStreamConsumed(\(jsTok)); } catch (e) {}
            setTimeout(function(){
              try { if (window.MusePool && window.MusePool.onHandoffRevealReady) window.MusePool.onHandoffRevealReady(\(jsReveal)); } catch (e) {}
              if (\(autoSend ? "true" : "false")) {
                var btn = document.querySelector('button[type="submit"], button[aria-label*="Send"], button[aria-label*="发送"]');
                if (btn && !btn.disabled) btn.click();
              }
            }, 350);
          } catch (e) {
            try { if (window.MusePool && window.MusePool.onHandoffRevealReady) window.MusePool.onHandoffRevealReady(\(jsReveal)); } catch (x) {}
          }
        })();
        """
    }

    public static func unavailableBadgeLabel(reason: String, chinese: Bool) -> String {
        switch reason {
        case MergedPoolStore.reasonMemberRemoved: return chinese ? "成员已移除" : "Member removed"
        case MergedPoolStore.reasonAccountDeleted: return chinese ? "账号已删除" : "Account deleted"
        case MergedPoolStore.reasonAccountLoggedOut: return chinese ? "账号已登出" : "Logged out"
        case MergedPoolStore.reasonAccountChanged: return chinese ? "账号已变更" : "Account changed"
        case MergedPoolStore.reasonThreadMissing: return chinese ? "对话不存在" : "Thread missing"
        default: return chinese ? "已失效" : "Unavailable"
        }
    }

    public static func guessMime(fromName name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".png") { return "image/png" }
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "image/jpeg" }
        if lower.hasSuffix(".webp") { return "image/webp" }
        if lower.hasSuffix(".gif") { return "image/gif" }
        if lower.hasSuffix(".mp4") { return "video/mp4" }
        if lower.hasSuffix(".mov") { return "video/quicktime" }
        if lower.hasSuffix(".webm") { return "video/webm" }
        if lower.hasSuffix(".pdf") { return "application/pdf" }
        return "application/octet-stream"
    }
}
