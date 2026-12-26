import Foundation

/// Microsoft Edge Translate client modeled after `airhunter/OnlyTranslate`'s
/// `entrypoints/service/microsoft.ts`, bridged from `WKWebView` via `MuseTranslate`
/// so requests bypass CSP/CORS and honor per-account proxy configurations.
public enum MicrosoftPageTranslateHelper {
    public static let primaryEndpoint = "https://edge.microsoft.com/translate/translatetext"
    public static let authEndpoint = "https://edge.microsoft.com/translate/auth"
    public static let fallbackEndpoint = "https://api-edge.cognitive.microsofttranslator.com/translate"
    public static let scriptResourceName = "page_translate"

    public enum TranslateError: LocalizedError {
        case invalidURL
        case invalidHTTPResponse
        case httpStatus(Int, String)
        case invalidResponse(String)

        public var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid Microsoft Translate URL"
            case .invalidHTTPResponse:
                return "Invalid response from translation service"
            case .httpStatus(let code, let body):
                return body.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(body.prefix(120))"
            case .invalidResponse(let detail):
                return "Invalid translation response: \(detail)"
            }
        }
    }

    private static let cacheLock = NSLock()
    private static var translationCache: [String: String] = [:]
    private static var cacheOrder: [String] = []
    private static let maxCacheEntries = 4000
    private static var cachedBearerToken: String?
    private static var tokenExpiresAt: Date = .distantPast

    /// Escapes plain text before submitting to `edge.microsoft.com/translate/translatetext`,
    /// matching `OnlyTranslate/entrypoints/service/microsoft.ts`.
    public static func escapePlainText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Unescapes HTML entities returned by `edge.microsoft.com/translate/translatetext`.
    public static func decodePlainText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    public static func targetLanguage(for langPref: String) -> String {
        LocaleHelper.isChinese(pref: langPref) ? "zh-Hans" : "en"
    }

    public static func parsePrimaryResponse(_ data: Data, expectedCount: Int) throws -> [String] {
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw TranslateError.invalidResponse("expected JSON array")
        }
        guard arr.count == expectedCount else {
            throw TranslateError.invalidResponse("expected \(expectedCount) results, got \(arr.count)")
        }
        var out: [String] = []
        out.reserveCapacity(arr.count)
        for item in arr {
            guard let translations = item["translations"] as? [[String: Any]],
                  let first = translations.first,
                  let text = first["text"] as? String else {
                throw TranslateError.invalidResponse("missing translated text")
            }
            out.append(decodePlainText(text))
        }
        return out
    }

    private static func cacheKey(targetLang: String, text: String) -> String {
        "\(targetLang)\u{0}\(text)"
    }

    private static func lookupCache(targetLang: String, text: String) -> String? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return translationCache[cacheKey(targetLang: targetLang, text: text)]
    }

    private static func storeCache(targetLang: String, text: String, translated: String) {
        let key = cacheKey(targetLang: targetLang, text: text)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if translationCache[key] == nil {
            cacheOrder.append(key)
        }
        translationCache[key] = translated
        if cacheOrder.count > maxCacheEntries {
            let overflow = cacheOrder.count - maxCacheEntries
            for k in cacheOrder.prefix(overflow) {
                translationCache.removeValue(forKey: k)
            }
            cacheOrder.removeFirst(overflow)
        }
    }

    public static func translateBatch(
        texts: [String],
        targetLang: String,
        proxy: String?,
        accountId: Int64?
    ) async throws -> [String] {
        guard !texts.isEmpty else { return [] }

        var results = Array<String?>(repeating: nil, count: texts.count)
        var missingIndices: [Int] = []
        var missingTexts: [String] = []

        for (idx, text) in texts.enumerated() {
            if let hit = lookupCache(targetLang: targetLang, text: text) {
                results[idx] = hit
            } else {
                missingIndices.append(idx)
                missingTexts.append(text)
            }
        }

        if missingTexts.isEmpty {
            return results.map { $0 ?? "" }
        }

        let session = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 20)
        defer { session.invalidateAndCancel() }

        // Split uncached texts into bounded chunks (<=20 items and <=4000 chars).
        var offset = 0
        while offset < missingTexts.count {
            var chunk: [String] = []
            var chunkIndices: [Int] = []
            var charCount = 0
            while offset < missingTexts.count {
                let item = missingTexts[offset]
                if !chunk.isEmpty && (chunk.count >= 20 || charCount + item.count > 4000) {
                    break
                }
                chunk.append(item)
                chunkIndices.append(missingIndices[offset])
                charCount += item.count
                offset += 1
            }

            let translatedChunk = try await requestChunk(
                chunk,
                targetLang: targetLang,
                session: session
            )
            for (i, origIdx) in chunkIndices.enumerated() {
                let translated = i < translatedChunk.count ? translatedChunk[i] : chunk[i]
                results[origIdx] = translated
                storeCache(targetLang: targetLang, text: chunk[i], translated: translated)
            }
        }

        return results.enumerated().map { idx, val in val ?? texts[idx] }
    }

    private static func requestChunk(
        _ texts: [String],
        targetLang: String,
        session: URLSession
    ) async throws -> [String] {
        var comps = URLComponents(string: primaryEndpoint)
        comps?.queryItems = [
            URLQueryItem(name: "from", value: ""),
            URLQueryItem(name: "to", value: targetLang),
            URLQueryItem(name: "isEnterpriseClient", value: "false")
        ]
        guard let url = comps?.url else { throw TranslateError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")
        let escapedPayload = texts.map { escapePlainText($0) }
        req.httpBody = try JSONSerialization.data(withJSONObject: escapedPayload, options: [])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TranslateError.invalidHTTPResponse
        }
        if (200..<300).contains(http.statusCode) {
            return try parsePrimaryResponse(data, expectedCount: texts.count)
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            return try await requestFallbackChunk(texts, targetLang: targetLang, session: session)
        }
        let body = String(data: data, encoding: .utf8) ?? ""
        throw TranslateError.httpStatus(http.statusCode, body)
    }

    private static func fetchBearerToken(session: URLSession) async throws -> String {
        cacheLock.lock()
        if let token = cachedBearerToken, Date() < tokenExpiresAt {
            cacheLock.unlock()
            return token
        }
        cacheLock.unlock()

        guard let url = URL(string: authEndpoint) else { throw TranslateError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TranslateError.invalidHTTPResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw TranslateError.httpStatus(http.statusCode, body)
        }
        let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !token.isEmpty else {
            throw TranslateError.invalidResponse("empty auth token")
        }
        cacheLock.lock()
        cachedBearerToken = token
        tokenExpiresAt = Date().addingTimeInterval(8 * 60)
        cacheLock.unlock()
        return token
    }

    private static func requestFallbackChunk(
        _ texts: [String],
        targetLang: String,
        session: URLSession
    ) async throws -> [String] {
        let token = try await fetchBearerToken(session: session)
        var comps = URLComponents(string: fallbackEndpoint)
        comps?.queryItems = [
            URLQueryItem(name: "from", value: ""),
            URLQueryItem(name: "to", value: targetLang),
            URLQueryItem(name: "api-version", value: "3.0")
        ]
        guard let url = comps?.url else { throw TranslateError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("WebMultiOpen-iOS/1.3", forHTTPHeaderField: "User-Agent")
        let payload = texts.map { ["Text": $0] }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TranslateError.invalidHTTPResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw TranslateError.httpStatus(http.statusCode, body)
        }
        return try parsePrimaryResponse(data, expectedCount: texts.count)
    }

    // MARK: - JS Bridge Script Builders

    public static func loadPageTranslateScript() -> String? {
        ScriptResources.load(scriptResourceName)
    }

    public static func buildStartScript(targetLang: String, bilingual: Bool) -> String? {
        guard let engine = loadPageTranslateScript() else { return nil }
        let langLiteral = ScriptResources.jsonQuote(targetLang)
        let biLiteral = bilingual ? "true" : "false"
        return """
        \(engine)
        (function(){
          try {
            window.__webmultiPageTranslate && window.__webmultiPageTranslate.start({ targetLang: \(langLiteral), bilingual: \(biLiteral) });
          } catch (e) {}
        })();
        """
    }

    public static func buildRestoreScript() -> String {
        """
        (function(){
          try {
            window.__webmultiPageTranslate && window.__webmultiPageTranslate.restore();
          } catch (e) {}
        })();
        """
    }

    public static func buildUpdateModeScript(bilingual: Bool) -> String {
        let biLiteral = bilingual ? "true" : "false"
        return """
        (function(){
          try {
            window.__webmultiPageTranslate && window.__webmultiPageTranslate.setBilingual(\(biLiteral));
          } catch (e) {}
        })();
        """
    }

    public static func buildResolveCallbackScript(
        requestId: String,
        translations: [String]?,
        error: String?
    ) -> String {
        let reqLit = ScriptResources.jsonQuote(requestId)
        let trLit: String
        if let translations,
           let data = try? JSONSerialization.data(withJSONObject: translations, options: []),
           let json = String(data: data, encoding: .utf8) {
            trLit = json
        } else {
            trLit = "null"
        }
        let errLit = error.map { ScriptResources.jsonQuote($0) } ?? "null"
        return """
        (function(){
          try {
            window.__webmultiTranslateResolve && window.__webmultiTranslateResolve(\(reqLit), \(trLit), \(errLit));
          } catch (e) {}
        })();
        """
    }
}
