import Foundation

/// Runtime language normalization and resolution matching upstream `LocaleHelper.java`.
public enum LocaleHelper {
    public static let langSystem = "system"
    public static let langZh = "zh"
    public static let langEn = "en"

    public static func normalize(_ raw: String?) -> String {
        guard let raw else { return langSystem }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        if s.isEmpty || s == langSystem || s == "auto" || s == "default" {
            return langSystem
        }
        if s == langZh || s.hasPrefix("zh-") { return langZh }
        if s == langEn || s.hasPrefix("en-") { return langEn }
        return langSystem
    }

    public static func resolveEffectiveLanguage(pref: String?, systemLanguageTag: String?) -> String {
        let norm = normalize(pref)
        if norm == langZh { return langZh }
        if norm == langEn { return langEn }
        let tag = systemLanguageTag ?? Locale.preferredLanguages.first ?? "en"
        let sys = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        if sys == langZh || sys.hasPrefix("zh-") { return langZh }
        return langEn
    }

    public static func isChinese(pref: String?) -> Bool {
        resolveEffectiveLanguage(pref: pref, systemLanguageTag: Locale.preferredLanguages.first) == langZh
    }

    public static func acceptLanguageHeader(pref: String?) -> String {
        isChinese(pref: pref) ? "zh-CN,zh;q=0.9,en;q=0.8" : "en-US,en;q=0.9"
    }

    public static func navigatorLanguage(pref: String?) -> String {
        isChinese(pref: pref) ? "zh-CN" : "en-US"
    }
}
