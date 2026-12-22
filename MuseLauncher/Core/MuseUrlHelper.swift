import Foundation

/// URL classification, site preset, and history navigation helper.
public enum MuseUrlHelper {
    public struct SitePreset: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let url: String
        public let defaultAvatar: String
        public let defaultNamePrefix: String

        public init(id: String, name: String, url: String, defaultAvatar: String, defaultNamePrefix: String) {
            self.id = id
            self.name = name
            self.url = url
            self.defaultAvatar = defaultAvatar
            self.defaultNamePrefix = defaultNamePrefix
        }

        public static let muse = SitePreset(
            id: "muse",
            name: "Muse",
            url: MuseUrlHelper.startURL,
            defaultAvatar: "m",
            defaultNamePrefix: "Muse"
        )
        public static let x = SitePreset(
            id: "x",
            name: "X (x.com)",
            url: MuseUrlHelper.xURL,
            defaultAvatar: "X",
            defaultNamePrefix: "X"
        )
        public static let antigravity = SitePreset(
            id: "antigravity",
            name: "Antigravity",
            url: MuseUrlHelper.antigravityURL,
            defaultAvatar: "AG",
            defaultNamePrefix: "Antigravity"
        )
        public static let github = SitePreset(
            id: "github",
            name: "GitHub",
            url: MuseUrlHelper.githubURL,
            defaultAvatar: "GH",
            defaultNamePrefix: "GitHub"
        )

        public static let presets: [SitePreset] = [.muse, .x, .antigravity, .github]
    }

    public static let startURL = "https://muse.ai/"
    public static let xURL = "https://x.com/"
    public static let antigravityURL = "https://antigravity.google.com/"
    public static let githubURL = "https://github.com/"
    public static let loginCookieName = "hatch_sess"

    public static func normalizeUserInputURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return nil }
        let isLocal = host == "localhost"
        let hasDot = host.contains(".")
        let isIPv6 = host.contains(":")
        guard isLocal || hasDot || isIPv6 else { return nil }
        if host.hasPrefix(".") || host.contains("..") || host.contains(" ") { return nil }
        components.scheme = scheme
        components.host = host
        if components.path.isEmpty {
            components.path = "/"
        }
        return components.string
    }

    public static func normalizeAccountHomeURL(_ raw: String?) -> String {
        normalizeUserInputURL(raw) ?? startURL
    }

    public static func isMusePage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return isHostOrSubdomain(host, domain: "muse.ai")
    }

    public static func isXPage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return isHostOrSubdomain(host, domain: "x.com")
            || isHostOrSubdomain(host, domain: "twitter.com")
    }

    public static func isAntigravityPage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return isHostOrSubdomain(host, domain: "antigravity.google.com")
    }

    public static func isGitHubPage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return isHostOrSubdomain(host, domain: "github.com")
    }

    public static func canonicalSiteDomain(for url: String?) -> String? {
        guard var host = extractHttpHost(url) else { return nil }
        for prefix in ["www.", "m.", "mobile."] {
            if host.hasPrefix(prefix), host.count > prefix.count {
                host = String(host.dropFirst(prefix.count))
            }
        }
        if host == "twitter.com" || host.hasSuffix(".twitter.com") {
            return "x.com"
        }
        return host.isEmpty ? nil : host
    }

    public static func isSameSite(_ url: String?, as homeURL: String) -> Bool {
        if isMusePage(homeURL) { return isMusePage(url) }
        if isXPage(homeURL) { return isXPage(url) }
        if isAntigravityPage(homeURL) { return isAntigravityPage(url) }
        if isGitHubPage(homeURL) { return isGitHubPage(url) }
        guard let targetHost = extractHttpHost(url),
              let homeHost = extractHttpHost(homeURL) else {
            return false
        }
        if isHostOrSubdomain(targetHost, domain: homeHost)
            || isHostOrSubdomain(homeHost, domain: targetHost) {
            return true
        }
        if let tCanon = canonicalSiteDomain(for: url),
           let hCanon = canonicalSiteDomain(for: homeURL) {
            return tCanon == hCanon
                || isHostOrSubdomain(tCanon, domain: hCanon)
                || isHostOrSubdomain(hCanon, domain: tCanon)
        }
        return false
    }

    public static func isExternalPage(_ url: String?) -> Bool {
        guard let host = extractHttpHost(url) else { return false }
        return !isHostOrSubdomain(host, domain: "muse.ai")
    }

    public static func isExternalPage(_ url: String?, homeURL: String) -> Bool {
        guard extractHttpHost(url) != nil else { return false }
        return !isSameSite(url, as: homeURL)
    }

    public static func shortSiteLabel(for url: String?) -> String {
        if isMusePage(url) { return "muse.ai" }
        if isXPage(url) { return "x.com" }
        if isAntigravityPage(url) { return "antigravity.google.com" }
        if isGitHubPage(url) { return "github.com" }
        return canonicalSiteDomain(for: url) ?? displayHost(url)
    }

    public static func defaultNamePrefix(for homeURL: String) -> String {
        if isMusePage(homeURL) { return "Muse" }
        if isXPage(homeURL) { return "X" }
        if isAntigravityPage(homeURL) { return "Antigravity" }
        if isGitHubPage(homeURL) { return "GitHub" }
        let label = shortSiteLabel(for: homeURL)
        return label.isEmpty ? "网页" : label
    }

    public static func defaultAvatar(for homeURL: String) -> String {
        if isMusePage(homeURL) { return "m" }
        if isXPage(homeURL) { return "X" }
        if isAntigravityPage(homeURL) { return "AG" }
        if isGitHubPage(homeURL) { return "GH" }
        let label = shortSiteLabel(for: homeURL)
        if let first = label.first {
            return String(first).uppercased()
        }
        return "W"
    }

    public static func isTrustedWebPermissionOrigin(_ origin: String?) -> Bool {
        guard let host = extractHttpHost(origin) else { return false }
        return isHostOrSubdomain(host, domain: "muse.ai")
            || isHostOrSubdomain(host, domain: "meta.ai")
            || isHostOrSubdomain(host, domain: "metaaiusercontent.com")
            || isHostOrSubdomain(host, domain: "ecto1usercontent.com")
            || isHostOrSubdomain(host, domain: "antigravity.google.com")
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

    public static func isAppStoreRedirectURL(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
        if scheme == "itms-apps" || scheme == "itms-appss" || scheme == "itms" {
            return true
        }
        if scheme == "http" || scheme == "https", let host = url.host?.lowercased() {
            return isHostOrSubdomain(host, domain: "apps.apple.com")
                || isHostOrSubdomain(host, domain: "itunes.apple.com")
        }
        return false
    }

    public static func shouldPromptExternalAppLaunch(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
        if isAppStoreRedirectURL(url) { return true }
        return !isWebViewInternalScheme(scheme)
    }

    public static func externalLaunchKey(for url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "twitter" || scheme == "x" {
            return "x-app"
        }
        if isAppStoreRedirectURL(url) {
            return "appstore"
        }
        if !scheme.isEmpty {
            return scheme
        }
        return url.absoluteString.lowercased()
    }

    public static func externalAppDisplayName(for url: URL, chinese: Bool) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "twitter" || scheme == "x" {
            return "X (Twitter)"
        }
        if isAppStoreRedirectURL(url) {
            return "App Store"
        }
        switch scheme {
        case "weixin", "wechat":
            return chinese ? "微信" : "WeChat"
        case "alipays", "alipay":
            return chinese ? "支付宝" : "Alipay"
        case "tg", "telegram":
            return "Telegram"
        case "mailto":
            return chinese ? "邮件应用" : "Mail"
        case "tel":
            return chinese ? "电话" : "Phone"
        default:
            if !scheme.isEmpty { return scheme }
            if let host = url.host, !host.isEmpty { return host }
            return chinese ? "外部应用" : "External App"
        }
    }

    public static func findLastMuseHistoryStep(_ historyUrls: [String], currentIndex: Int) -> Int {
        findLastHomeHistoryStep(historyUrls, currentIndex: currentIndex, homeURL: startURL)
    }

    public static func findLastHomeHistoryStep(_ historyUrls: [String], currentIndex: Int, homeURL: String) -> Int {
        guard !historyUrls.isEmpty else { return 0 }
        let start = min(currentIndex - 1, historyUrls.count - 1)
        guard start >= 0 else { return 0 }
        for i in stride(from: start, through: 0, by: -1) {
            if isSameSite(historyUrls[i], as: homeURL) {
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
