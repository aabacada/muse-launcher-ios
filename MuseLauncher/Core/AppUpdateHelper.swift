import Foundation

/// GitHub Releases updater pointing to `aabacada/muse-launcher-ios`, porting upstream `AppUpdateHelper.java`.
public enum AppUpdateHelper {
    public static let releasesAPIURL = "https://api.github.com/repos/aabacada/muse-launcher-ios/releases/latest"
    public static let releasesWebURL = "https://github.com/aabacada/muse-launcher-ios/releases/latest"
    public static let autoCheckIntervalSeconds: TimeInterval = 24 * 60 * 60

    public struct ReleaseInfo: Equatable {
        public let tagName: String
        public let versionName: String
        public let title: String
        public let notes: String
        public let ipaURL: String
        public let ipaName: String
        public let ipaSizeBytes: Int64
        public let htmlURL: String
        public let sha256URL: String
        public let sha256Name: String

        public var trollStoreInstallURL: URL? {
            guard !ipaURL.isEmpty,
                  let encoded = ipaURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "apple-magnifier://install?url=\(encoded)")
        }
    }

    public static func shouldAutoCheck(lastCheckTimestamp: TimeInterval, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        if lastCheckTimestamp <= 0 { return true }
        return (now - lastCheckTimestamp) >= autoCheckIntervalSeconds
    }

    public static func normalizeVersion(_ raw: String?) -> String {
        guard let raw else { return "" }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    public static func isNewerVersion(remote: String?, current: String?) -> Bool {
        guard let r = parseVersionParts(remote),
              let c = parseVersionParts(current) else {
            return false
        }
        let len = max(r.count, c.count)
        for i in 0..<len {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }

    private static func parseVersionParts(_ raw: String?) -> [Int]? {
        var s = normalizeVersion(raw)
        guard !s.isEmpty else { return nil }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        var nums: [Int] = []
        for p in parts {
            let seg = p.trimmingCharacters(in: .whitespaces)
            guard !seg.isEmpty, seg.allSatisfy(\.isNumber), let n = Int(seg) else {
                return nil
            }
            nums.append(n)
        }
        return nums
    }

    public static func cleanReleaseNotes(_ rawBody: String?) -> String {
        guard let rawBody, !rawBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ""
        }
        let lines = rawBody.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [String] = []
        var prevBlank = false
        for line in lines {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !out.isEmpty && !prevBlank {
                    out.append("")
                    prevBlank = true
                }
                continue
            }
            if trimmed.hasPrefix("---") || trimmed.hasPrefix("___") { continue }
            while trimmed.hasPrefix("#") {
                trimmed = String(trimmed.dropFirst())
            }
            trimmed = trimmed.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                trimmed = "• " + String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            out.append(trimmed)
            prevBlank = false
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func parseReleaseJSON(_ json: String?) -> ReleaseInfo? {
        guard let json,
              let data = json.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let tagName = ((o["tag_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tagName.isEmpty else { return nil }
        let versionName = normalizeVersion(tagName)
        let title = ((o["name"] as? String) ?? tagName).trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = cleanReleaseNotes(o["body"] as? String)
        let htmlURL = ((o["html_url"] as? String) ?? releasesWebURL).trimmingCharacters(in: .whitespacesAndNewlines)

        var ipaURL = ""
        var ipaName = ""
        var ipaSize: Int64 = 0
        var shaURL = ""
        var shaName = ""

        if let assets = o["assets"] as? [[String: Any]] {
            var candidates: [[String: Any]] = []
            for a in assets {
                let name = ((a["name"] as? String) ?? "").lowercased()
                if name.hasSuffix(".ipa") {
                    candidates.append(a)
                }
            }
            // Prefer unsigned or universal release ipa cleanly.
            let chosen = candidates.first(where: {
                let n = (($0["name"] as? String) ?? "").lowercased()
                return !n.contains("debug")
            }) ?? candidates.first

            if let chosen {
                ipaName = (chosen["name"] as? String) ?? ""
                ipaURL = (chosen["browser_download_url"] as? String) ?? ""
                if let sizeNum = chosen["size"] as? NSNumber {
                    ipaSize = sizeNum.int64Value
                }
                let expectedSha = (ipaName + ".sha256").lowercased()
                if let shaAsset = assets.first(where: { (($0["name"] as? String) ?? "").lowercased() == expectedSha }) {
                    shaName = (shaAsset["name"] as? String) ?? ""
                    shaURL = (shaAsset["browser_download_url"] as? String) ?? ""
                }
            }
        }

        return ReleaseInfo(
            tagName: tagName,
            versionName: versionName,
            title: title,
            notes: notes,
            ipaURL: ipaURL,
            ipaName: ipaName,
            ipaSizeBytes: ipaSize,
            htmlURL: htmlURL,
            sha256URL: shaURL,
            sha256Name: shaName
        )
    }

    public static func fetchLatestRelease(proxy: String?, accountId: Int64? = nil) async throws -> ReleaseInfo? {
        guard let url = URL(string: releasesAPIURL) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MuseLauncher-iOS/1.1", forHTTPHeaderField: "User-Agent")

        if let proxy, !proxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let proxied = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 10)
            defer { proxied.invalidateAndCancel() }
            if let (data, resp) = try? await proxied.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let text = String(data: data, encoding: .utf8) {
                return parseReleaseJSON(text)
            }
        }

        let direct = ProxyHelper.makeURLSession(proxy: nil, timeout: 12)
        defer { direct.invalidateAndCancel() }
        let (data, resp) = try await direct.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        return parseReleaseJSON(String(data: data, encoding: .utf8))
    }

    public static func currentAppVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }
}
