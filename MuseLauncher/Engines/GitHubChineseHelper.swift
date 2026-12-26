import Foundation
import ZIPFoundation

/// Full Simplified Chinese translator for `github.com`, powered by `setube/github-chinese`
/// compiled `locale-zh-cn.js` bundle with optional online updates from GitHub Releases.
public enum GitHubChineseHelper {
    public static let upstreamLatestReleaseAPI = "https://api.github.com/repos/setube/github-chinese/releases/latest"
    public static let bundledLocaleResourceName = "github_chinese_locale_zh_cn"
    public static let engineResourceName = "github_chinese_lite"
    public static let cacheFileName = "github_chinese_locale_cached.js"
    public static let cacheVersionFileName = "github_chinese_locale_version.txt"
    public static let bundledVersionLabel = "v1.9.7"

    public enum UpdateError: LocalizedError {
        case invalidURL
        case invalidHTTPResponse
        case httpStatus(Int)
        case assetNotFound
        case zipExtractFailed
        case invalidPayload

        public var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid GitHub Chinese release URL"
            case .invalidHTTPResponse:
                return "Invalid server response"
            case .httpStatus(let code):
                return "HTTP \(code)"
            case .assetNotFound:
                return "No compatible release archive found"
            case .zipExtractFailed:
                return "Failed to extract locale-zh-cn.js from archive"
            case .invalidPayload:
                return "Downloaded GitHub Chinese dictionary failed validation"
            }
        }
    }

    public static func cachedLocaleFileURL() -> URL {
        AccountsStore.appSupportDirectory().appendingPathComponent(cacheFileName)
    }

    public static func cachedVersionFileURL() -> URL {
        AccountsStore.appSupportDirectory().appendingPathComponent(cacheVersionFileName)
    }

    public static func hasCachedUpdate() -> Bool {
        let url = cachedLocaleFileURL()
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return false
        }
        return size.intValue > 200_000
    }

    public static func clearCachedUpdate() {
        try? FileManager.default.removeItem(at: cachedLocaleFileURL())
        try? FileManager.default.removeItem(at: cachedVersionFileURL())
    }

    public static func currentVersionLabel() -> String {
        if hasCachedUpdate(),
           let tag = try? String(contentsOf: cachedVersionFileURL(), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !tag.isEmpty {
            return tag
        }
        return bundledVersionLabel
    }

    public static func isValidLocaleBundle(_ text: String) -> Bool {
        text.count >= 200_000
            && text.contains("__githubChineseLocales")
            && text.contains("zh-CN")
    }

    public static func loadLocaleScript() -> String? {
        let cachedURL = cachedLocaleFileURL()
        if let cached = try? String(contentsOf: cachedURL, encoding: .utf8),
           isValidLocaleBundle(cached) {
            return cached
        }
        return ScriptResources.load(bundledLocaleResourceName)
    }

    public static func loadEngineScript() -> String? {
        ScriptResources.load(engineResourceName)
    }

    /// Backwards-compatible alias for unit tests and legacy callers.
    public static func loadOverlayScript() -> String? {
        loadEngineScript()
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

    public static func buildReinstallSyncScript(enabled: Bool) -> String {
        let lang = enabled ? "zh" : "en"
        return """
        (function(){
          try {
            window.__webmultiGitHubHansTargetLang = '\(lang)';
            if (typeof window.__webmultiGitHubReinstall === 'function') {
              window.__webmultiGitHubReinstall();
            }
            if (typeof window.__webmultiGitHubSetLang === 'function') {
              window.__webmultiGitHubSetLang('\(lang)');
            }
          } catch (e) {}
        })();
        """
    }

    /// Builds a self-contained injection script for initial page load or unit testing.
    /// Runtime callers should prefer checking `window.__webmultiGitHubHansInstalled` first
    /// to avoid re-evaluating the ~4.2MB locale bundle on every SPA URL change.
    public static func buildInjectScript(enabled: Bool) -> String? {
        if !enabled {
            return buildSyncScript(enabled: false)
        }
        guard let engineJS = loadEngineScript() else {
            return nil
        }
        let localeJS = loadLocaleScript() ?? ""
        return """
        window.__webmultiGitHubHansTargetLang = 'zh';
        if (window.__webmultiGitHubHansInstalled === true) {
          \(buildSyncScript(enabled: true))
        } else {
          \(localeJS)
          \(engineJS)
        }
        """
    }

    public static func updateFromGitHub(proxy: String?, accountId: Int64?) async throws -> String {
        guard let metaURL = URL(string: upstreamLatestReleaseAPI) else {
            throw UpdateError.invalidURL
        }
        let session = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 45)
        defer { session.invalidateAndCancel() }

        var metaReq = URLRequest(url: metaURL)
        metaReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        metaReq.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        metaReq.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")

        let (metaData, metaResp) = try await session.data(for: metaReq)
        guard let httpMeta = metaResp as? HTTPURLResponse else {
            throw UpdateError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpMeta.statusCode) else {
            throw UpdateError.httpStatus(httpMeta.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: metaData) as? [String: Any],
              let assets = json["assets"] as? [[String: Any]] else {
            throw UpdateError.invalidPayload
        }
        let tag = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "latest"

        guard let assetURLString = pickReleaseZipAssetURL(from: assets),
              let assetURL = URL(string: assetURLString) else {
            throw UpdateError.assetNotFound
        }

        var zipReq = URLRequest(url: assetURL)
        zipReq.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")
        let (tmpFile, zipResp) = try await session.download(for: zipReq)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        guard let httpZip = zipResp as? HTTPURLResponse else {
            throw UpdateError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpZip.statusCode) else {
            throw UpdateError.httpStatus(httpZip.statusCode)
        }

        guard let archive = Archive(url: tmpFile, accessMode: .read),
              let entry = archive.first(where: { e in
                  e.path == "locale-zh-cn.js" || e.path.hasSuffix("/locale-zh-cn.js")
              }) else {
            throw UpdateError.zipExtractFailed
        }

        var extracted = Data()
        _ = try archive.extract(entry) { chunk in
            extracted.append(chunk)
        }

        guard let text = String(data: extracted, encoding: .utf8),
              isValidLocaleBundle(text) else {
            throw UpdateError.invalidPayload
        }

        try Data(text.utf8).write(to: cachedLocaleFileURL(), options: .atomic)
        try Data(tag.utf8).write(to: cachedVersionFileURL(), options: .atomic)
        return tag
    }

    static func pickReleaseZipAssetURL(from assets: [[String: Any]]) -> String? {
        func match(_ predicate: (String) -> Bool) -> String? {
            for asset in assets {
                guard let name = asset["name"] as? String,
                      let url = asset["browser_download_url"] as? String,
                      !url.isEmpty,
                      predicate(name.lowercased()) else { continue }
                return url
            }
            return nil
        }
        return match { $0.hasSuffix("-chrome.zip") }
            ?? match { $0.hasSuffix("-edge.zip") }
            ?? match { $0.hasSuffix(".zip") && !$0.hasSuffix("-sources.zip") }
    }
}
