import Foundation

/// URL classification and history navigation helper matching upstream `MuseUrlHelper.java`.
public enum MuseUrlHelper {
    public static let startURL = "https://muse.ai/"
    public static let loginCookieName = "hatch_sess"

    public static func isMusePage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return isHostOrSubdomain(host, domain: "muse.ai")
    }

    public static func isExternalPage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return !isHostOrSubdomain(host, domain: "muse.ai")
    }

    public static func isTrustedWebPermissionOrigin(_ origin: String?) -> Bool {
        guard let host = extractHttpHost(origin) else { return false }
        return isHostOrSubdomain(host, domain: "muse.ai")
            || isHostOrSubdomain(host, domain: "meta.ai")
            || isHostOrSubdomain(host, domain: "metaaiusercontent.com")
            || isHostOrSubdomain(host, domain: "ecto1usercontent.com")
    }

    public static func isWebViewInternalScheme(_ scheme: String?) -> Bool {
        guard let scheme, !scheme.isEmpty else { return false }
        switch scheme.lowercased() {
        case "http", "https", "about", "blob", "data", "javascript":
            return true
        default:
            return false
        }
    }

    public static func findLastMuseHistoryStep(_ historyUrls: [String], currentIndex: Int) -> Int {
        guard !historyUrls.isEmpty else { return 0 }
        let start = min(currentIndex - 1, historyUrls.count - 1)
        guard start >= 0 else { return 0 }
        for i in stride(from: start, through: 0, by: -1) {
            if isMusePage(historyUrls[i]) {
                return i - currentIndex
            }
        }
        return 0
    }

    public static func displayHost(_ origin: String?) -> String {
        if let host = extractHttpHost(origin) { return host }
        return origin ?? ""
    }

    public static func extractHttpHost(_ url: String?) -> String? {
        guard let url else { return nil }
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host.isEmpty ? nil : host
    }

    private static func isHostOrSubdomain(_ host: String, domain: String) -> Bool {
        host == domain || host.hasSuffix(".\(domain)")
    }
}
