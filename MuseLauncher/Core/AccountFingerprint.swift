import Foundation

/// Built-in regional presets aligned with https://ip.cx/claude detection signals.
public enum FingerprintRegion: String, CaseIterable, Codable, Identifiable, Hashable {
    case us = "US"
    case jp = "JP"
    case kr = "KR"
    case sg = "SG"
    case hk = "HK"
    case cn = "CN"
    case gb = "GB"

    public var id: String { rawValue }

    public var flag: String {
        switch self {
        case .us: return "🇺🇸"
        case .jp: return "🇯🇵"
        case .kr: return "🇰🇷"
        case .sg: return "🇸🇬"
        case .hk: return "🇭🇰"
        case .cn: return "🇨🇳"
        case .gb: return "🇬🇧"
        }
    }

    public func name(zh: Bool) -> String {
        switch self {
        case .us: return zh ? "美国" : "United States"
        case .jp: return zh ? "日本" : "Japan"
        case .kr: return zh ? "韩国" : "South Korea"
        case .sg: return zh ? "新加坡" : "Singapore"
        case .hk: return zh ? "香港" : "Hong Kong"
        case .cn: return zh ? "中国大陆" : "China Mainland"
        case .gb: return zh ? "英国" : "United Kingdom"
        }
    }

    public var defaultPrimaryLanguage: String {
        switch self {
        case .us: return "en-US"
        case .jp: return "ja-JP"
        case .kr: return "ko-KR"
        case .sg: return "en-SG"
        case .hk: return "en-HK"
        case .cn: return "zh-CN"
        case .gb: return "en-GB"
        }
    }
}

public enum FingerprintBrowserProfile: String, CaseIterable, Codable, Identifiable, Hashable {
    case iphoneSafari = "iphone_safari"
    case macosSafari = "macos_safari"
    case chromeMac = "chrome_mac"
    case custom = "custom"

    public var id: String { rawValue }

    public func displayName(zh: Bool) -> String {
        switch self {
        case .iphoneSafari: return zh ? "iPhone Safari 18 (纯净)" : "iPhone Safari 18"
        case .macosSafari: return zh ? "macOS Safari 18" : "macOS Safari 18"
        case .chromeMac: return zh ? "Chrome 132 macOS" : "Chrome 132 macOS"
        case .custom: return zh ? "自定义 UA" : "Custom UA"
        }
    }

    public var defaultUserAgent: String {
        switch self {
        case .iphoneSafari:
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1"
        case .macosSafari:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"
        case .chromeMac:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
        case .custom:
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1"
        }
    }
}

public enum FingerprintDeviceBrand: String, CaseIterable, Codable, Identifiable, Hashable {
    case appleIphone = "apple_iphone"
    case appleMac = "apple_mac"
    case googlePixel = "google_pixel"

    public var id: String { rawValue }

    public func displayName(zh: Bool) -> String {
        switch self {
        case .appleIphone: return "Apple iPhone"
        case .appleMac: return "Apple Mac"
        case .googlePixel: return "Google Pixel"
        }
    }
}

public enum FingerprintEmojiStyle: String, CaseIterable, Codable, Identifiable, Hashable {
    case apple = "apple"
    case google = "google"
    case microsoft = "microsoft"

    public var id: String { rawValue }

    public func displayName(zh: Bool) -> String {
        switch self {
        case .apple: return zh ? "Apple 风格 (iOS 原生)" : "Apple Style"
        case .google: return zh ? "Google 风格" : "Google Style"
        case .microsoft: return zh ? "Microsoft 风格" : "Microsoft Style"
        }
    }

    public var riskPoints: Int {
        switch self {
        case .apple, .google: return 0
        case .microsoft: return 1
        }
    }
}

/// Per-account browser fingerprint profile covering all 10 https://ip.cx/claude detection signals.
public struct AccountFingerprint: Codable, Equatable, Hashable {
    public struct SignalScore: Identifiable, Equatable {
        public let id: String
        public let titleZh: String
        public let titleEn: String
        public let weight: Int
        public let score: Int
        public let detail: String

        public func title(zh: Bool) -> String { zh ? titleZh : titleEn }
    }

    public enum RiskTier: Equatable {
        case low
        case medium
        case high

        public func label(zh: Bool) -> String {
            switch self {
            case .low: return zh ? "低风险" : "Low Risk"
            case .medium: return zh ? "中等风险" : "Medium Risk"
            case .high: return zh ? "高风险" : "High Risk"
            }
        }
    }

    public struct RiskAssessment: Equatable {
        public let totalScore: Int
        public let tier: RiskTier
        public let signals: [SignalScore]

        public var hits: [SignalScore] {
            signals.filter { $0.score > 0 }
        }
    }

    public static let checkPageURL = "https://ip.cx/claude"
    public static let defaultSafariUA = FingerprintBrowserProfile.iphoneSafari.defaultUserAgent

    public var enabled: Bool
    public var presetKey: String
    public var baseRegionKey: String
    public var timezone: String
    public var languages: String
    public var isolateChineseFonts: Bool
    public var isolateVendorFonts: Bool
    public var blockWebRTC: Bool
    public var browserProfile: FingerprintBrowserProfile
    public var customUserAgent: String
    public var deviceBrand: FingerprintDeviceBrand
    public var intlLocale: String
    public var autoSyncOffset: Bool
    public var utcOffsetHours: Int
    public var emojiStyle: FingerprintEmojiStyle

    public init(
        enabled: Bool = false,
        presetKey: String = "off",
        baseRegionKey: String = "US",
        timezone: String = "America/Los_Angeles",
        languages: String = "en-US, en",
        isolateChineseFonts: Bool = true,
        isolateVendorFonts: Bool = true,
        blockWebRTC: Bool = true,
        browserProfile: FingerprintBrowserProfile = .iphoneSafari,
        customUserAgent: String = "",
        deviceBrand: FingerprintDeviceBrand = .appleIphone,
        intlLocale: String = "en-US",
        autoSyncOffset: Bool = true,
        utcOffsetHours: Int = -8,
        emojiStyle: FingerprintEmojiStyle = .apple
    ) {
        self.enabled = enabled
        self.presetKey = presetKey
        self.baseRegionKey = baseRegionKey
        self.timezone = timezone
        self.languages = languages
        self.isolateChineseFonts = isolateChineseFonts
        self.isolateVendorFonts = isolateVendorFonts
        self.blockWebRTC = blockWebRTC
        self.browserProfile = browserProfile
        self.customUserAgent = customUserAgent
        self.deviceBrand = deviceBrand
        self.intlLocale = intlLocale
        self.autoSyncOffset = autoSyncOffset
        self.utcOffsetHours = utcOffsetHours
        self.emojiStyle = emojiStyle
    }

    public static let disabled = AccountFingerprint(
        enabled: false,
        presetKey: "off",
        baseRegionKey: "US",
        timezone: "America/Los_Angeles",
        languages: "en-US, en",
        isolateChineseFonts: true,
        isolateVendorFonts: true,
        blockWebRTC: true,
        browserProfile: .iphoneSafari,
        customUserAgent: "",
        deviceBrand: .appleIphone,
        intlLocale: "en-US",
        autoSyncOffset: true,
        utcOffsetHours: -8,
        emojiStyle: .apple
    )

    public static let realDeviceBaseline = AccountFingerprint(
        enabled: true,
        presetKey: "CN",
        baseRegionKey: "CN",
        timezone: "Asia/Shanghai",
        languages: "zh-CN, zh-Hans-CN",
        isolateChineseFonts: false,
        isolateVendorFonts: false,
        blockWebRTC: true,
        browserProfile: .iphoneSafari,
        customUserAgent: "",
        deviceBrand: .appleIphone,
        intlLocale: "zh-CN",
        autoSyncOffset: true,
        utcOffsetHours: 8,
        emojiStyle: .apple
    )

    public static func preset(for region: FingerprintRegion) -> AccountFingerprint {
        switch region {
        case .us:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "America/Los_Angeles", languages: "en-US, en",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "en-US", autoSyncOffset: true, utcOffsetHours: -8, emojiStyle: .apple
            )
        case .jp:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Asia/Tokyo", languages: "ja-JP, ja, en-US",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "ja-JP", autoSyncOffset: true, utcOffsetHours: 9, emojiStyle: .apple
            )
        case .kr:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Asia/Seoul", languages: "ko-KR, ko, en-US",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "ko-KR", autoSyncOffset: true, utcOffsetHours: 9, emojiStyle: .apple
            )
        case .sg:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Asia/Singapore", languages: "en-SG, en-US, en",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "en-SG", autoSyncOffset: true, utcOffsetHours: 8, emojiStyle: .apple
            )
        case .hk:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Asia/Hong_Kong", languages: "en-HK, zh-HK, en",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "en-HK", autoSyncOffset: true, utcOffsetHours: 8, emojiStyle: .apple
            )
        case .cn:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Asia/Shanghai", languages: "zh-CN, zh-Hans-CN, zh",
                isolateChineseFonts: false, isolateVendorFonts: false, blockWebRTC: false,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "zh-CN", autoSyncOffset: true, utcOffsetHours: 8, emojiStyle: .apple
            )
        case .gb:
            return AccountFingerprint(
                enabled: true, presetKey: region.rawValue, baseRegionKey: region.rawValue,
                timezone: "Europe/London", languages: "en-GB, en",
                isolateChineseFonts: true, isolateVendorFonts: true, blockWebRTC: true,
                browserProfile: .iphoneSafari, customUserAgent: "", deviceBrand: .appleIphone,
                intlLocale: "en-GB", autoSyncOffset: true, utcOffsetHours: 0, emojiStyle: .apple
            )
        }
    }

    public static let commonTimezones: [String] = [
        "America/Los_Angeles",
        "America/New_York",
        "Asia/Tokyo",
        "Asia/Seoul",
        "Asia/Singapore",
        "Asia/Hong_Kong",
        "Asia/Taipei",
        "Asia/Shanghai",
        "Asia/Urumqi",
        "Europe/London",
        "Europe/Berlin",
        "Australia/Sydney"
    ]

    public var baseRegion: FingerprintRegion {
        if let matched = FingerprintRegion(rawValue: baseRegionKey) {
            return matched
        }
        if let matched = FingerprintRegion(rawValue: presetKey) {
            return matched
        }
        return .us
    }

    private func matchesPresetCoreSignals(_ p: AccountFingerprint) -> Bool {
        timezone == p.timezone
            && isolateChineseFonts == p.isolateChineseFonts
            && isolateVendorFonts == p.isolateVendorFonts
            && blockWebRTC == p.blockWebRTC
            && browserProfile == p.browserProfile
            && customUserAgent == p.customUserAgent
            && deviceBrand == p.deviceBrand
            && intlLocale == p.intlLocale
            && autoSyncOffset == p.autoSyncOffset
            && utcOffsetHours == p.utcOffsetHours
            && emojiStyle == p.emojiStyle
    }

    private func matchesPresetAllowingSimplifiedChinese(_ p: AccountFingerprint) -> Bool {
        guard matchesPresetCoreSignals(p) else { return false }
        let normLang = languages.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normLang == p.languages.lowercased() {
            return true
        }
        return isUsingSimplifiedChineseLanguage
    }

    public mutating func applyRegionPreset(_ region: FingerprintRegion) {
        self = Self.preset(for: region)
    }

    public mutating func markCustomIfNeeded() {
        enabled = true
        let base = baseRegion
        let expected = Self.preset(for: base)
        presetKey = matchesPresetAllowingSimplifiedChinese(expected) ? base.rawValue : "custom"
    }

    public mutating func applyRegionDefaultLanguage() {
        let base = baseRegion
        let expected = Self.preset(for: base)
        enabled = true
        baseRegionKey = base.rawValue
        languages = expected.languages
        presetKey = matchesPresetAllowingSimplifiedChinese(expected) ? base.rawValue : "custom"
    }

    public mutating func applySimplifiedChineseLanguage() {
        let base = baseRegion
        let baseFirst = base.defaultPrimaryLanguage
        enabled = true
        baseRegionKey = base.rawValue
        languages = base == .cn ? "zh-CN, zh-Hans-CN, zh" : "zh-CN, zh-Hans-CN, \(baseFirst)"
        let expected = Self.preset(for: base)
        presetKey = matchesPresetAllowingSimplifiedChinese(expected) ? base.rawValue : "custom"
    }

    public var isUsingRegionDefaultLanguage: Bool {
        let expected = Self.preset(for: baseRegion).languages.lowercased()
        return languages.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == expected
    }

    public var isUsingSimplifiedChineseLanguage: Bool {
        let first = languages
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .first(where: { !$0.isEmpty }) ?? ""
        return first == "zh-cn" || first == "zh-hans" || first == "zh-hans-cn"
    }

    public static func utcOffsetHours(forTimezone tz: String, fallback: Int) -> Int {
        switch tz {
        case "America/Los_Angeles": return -8
        case "America/New_York": return -5
        case "Asia/Tokyo", "Asia/Seoul": return 9
        case "Asia/Singapore", "Asia/Hong_Kong", "Asia/Taipei", "Asia/Shanghai": return 8
        case "Asia/Urumqi": return 6
        case "Europe/London": return 0
        case "Europe/Berlin": return 1
        case "Australia/Sydney": return 11
        default:
            if let zone = TimeZone(identifier: tz) {
                return Int((Double(zone.secondsFromGMT()) / 3600.0).rounded())
            }
            return fallback
        }
    }

    public var resolvedUTCOffsetHours: Int {
        if autoSyncOffset {
            return Self.utcOffsetHours(forTimezone: timezone, fallback: utcOffsetHours)
        }
        return utcOffsetHours
    }

    public static func formatUTCOffset(_ hours: Int) -> String {
        if hours == 0 { return "UTC+0" }
        return hours > 0 ? "UTC+\(hours)" : "UTC\(hours)"
    }

    public var languageList: [String] {
        let parsed = languages
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parsed.isEmpty ? ["en-US", "en"] : parsed
    }

    public var resolvedAcceptLanguage: String {
        let list = languageList
        var parts: [String] = []
        for (idx, tag) in list.enumerated() {
            if idx == 0 {
                parts.append(tag)
            } else {
                let q = max(0.1, 1.0 - Double(idx) * 0.1)
                parts.append(String(format: "%@;q=%.1f", tag, q))
            }
        }
        return parts.joined(separator: ",")
    }

    public var resolvedUserAgent: String {
        if browserProfile == .custom {
            let trimmed = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? Self.defaultSafariUA : trimmed
        }
        return browserProfile.defaultUserAgent
    }

    public var resolvedPlatform: String {
        switch deviceBrand {
        case .appleIphone: return "iPhone"
        case .appleMac: return "MacIntel"
        case .googlePixel: return "Linux armv8l"
        }
    }

    public var runtimeSignature: String {
        guard enabled else { return "fp_off" }
        return [
            "on", presetKey, timezone, languages,
            isolateChineseFonts ? "1" : "0",
            isolateVendorFonts ? "1" : "0",
            blockWebRTC ? "1" : "0",
            browserProfile.rawValue, customUserAgent,
            deviceBrand.rawValue, intlLocale,
            autoSyncOffset ? "auto" : "manual",
            String(resolvedUTCOffsetHours),
            emojiStyle.rawValue
        ].joined(separator: "|")
    }

    public func shortBadgeText(zh: Bool) -> String {
        guard enabled else { return zh ? "未开启" : "Off" }
        if let region = FingerprintRegion(rawValue: presetKey) {
            let base = "\(region.flag) \(region.name(zh: zh))"
            if region != .cn && isUsingSimplifiedChineseLanguage && !isUsingRegionDefaultLanguage {
                return zh ? "\(base) · 简中" : "\(base) · zh-CN"
            }
            return base
        }
        return zh ? "🎛️ 自定义" : "Custom"
    }

    public var flagBadge: String? {
        guard enabled else { return nil }
        if let region = FingerprintRegion(rawValue: presetKey) {
            return region.flag
        }
        return "⚙"
    }

    public static func inferRegion(fromProxy rawProxy: String) -> FingerprintRegion? {
        let lower = rawProxy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }

        let decoded = lower.removingPercentEncoding ?? lower
        let checks: [(FingerprintRegion, [String])] = [
            (.us, ["🇺🇸", "美国", "los angeles", "new york", "san jose", "seattle", "dallas", "chicago", "ashburn", "usa", "-us-", "_us_", ".us."]),
            (.jp, ["🇯🇵", "日本", "tokyo", "osaka", "japan", "jpn", "-jp-", "_jp_", ".jp."]),
            (.kr, ["🇰🇷", "韩国", "seoul", "korea", "kor", "-kr-", "_kr_", ".kr."]),
            (.sg, ["🇸🇬", "新加坡", "singapore", "sgp", "-sg-", "_sg_", ".sg."]),
            (.hk, ["🇭🇰", "香港", "hong kong", "hongkong", "hkg", "-hk-", "_hk_", ".hk."]),
            (.gb, ["🇬🇧", "英国", "london", "united kingdom", "britain", "gbr", "-gb-", "_gb_", "-uk-", "_uk_"]),
            (.cn, ["🇨🇳", "中国", "shanghai", "beijing", "shenzhen", "guangzhou", "china", "chn", "-cn-", "_cn_", ".cn."])
        ]
        for (region, keywords) in checks {
            if keywords.contains(where: { decoded.contains($0) }) {
                return region
            }
        }
        // Check trailing fragment tokens like #US01
        if let hashIdx = decoded.lastIndex(of: "#") {
            let frag = String(decoded[decoded.index(after: hashIdx)...])
            let shortTokens: [(FingerprintRegion, String)] = [
                (.us, "us"), (.jp, "jp"), (.kr, "kr"), (.sg, "sg"), (.hk, "hk"), (.gb, "uk"), (.gb, "gb"), (.cn, "cn")
            ]
            for (region, tok) in shortTokens {
                if frag.range(of: "(^|[^a-z])\(tok)([^a-z]|$)", options: .regularExpression) != nil {
                    return region
                }
            }
        }
        return nil
    }

    public func evaluateRisk() -> RiskAssessment {
        Self.evaluateRisk(for: self)
    }

    public static func evaluateRisk(for fp: AccountFingerprint) -> RiskAssessment {
        let cfg = fp.enabled ? fp : Self.realDeviceBaseline
        let tz = cfg.timezone.trimmingCharacters(in: .whitespacesAndNewlines)
        let langsLower = cfg.languages.lowercased()
        let firstLang = cfg.languageList.first?.lowercased() ?? ""
        let intlLower = cfg.intlLocale.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let uaLower = cfg.resolvedUserAgent.lowercased()
        let offset = cfg.resolvedUTCOffsetHours

        let cnTzFull: Set<String> = ["Asia/Shanghai", "Asia/Urumqi", "Asia/Chongqing", "Asia/Harbin"]
        let cnTzPartial: Set<String> = ["Asia/Hong_Kong", "Asia/Macau"]

        let sTz = cnTzFull.contains(tz) ? 24 : (cnTzPartial.contains(tz) ? 10 : 0)

        let sLang: Int
        if firstLang == "zh-cn" || firstLang == "zh-hans-cn" || firstLang == "zh-hans" || firstLang == "zh" {
            sLang = 18
        } else if firstLang == "zh-hk" || firstLang == "zh-mo" {
            sLang = 9
        } else if langsLower.contains("zh-cn") || langsLower.contains("zh-hans") {
            sLang = 12
        } else if langsLower.contains("zh-hk") || langsLower.contains("zh-mo") {
            sLang = 5
        } else {
            sLang = 0
        }

        let sFonts = cfg.isolateChineseFonts ? 0 : 14
        let sVendorFonts = cfg.isolateVendorFonts ? 0 : 10
        let sWebRTC = cfg.blockWebRTC ? 0 : 10

        let cnBrowserKeywords = ["micromessenger", "qq/", "quark", "ucbrowser", "baiduboxapp", "sogou", "360se", "bytedance", "douyin"]
        let sCnBrowser = cnBrowserKeywords.contains(where: { uaLower.contains($0) }) ? 8 : 0

        let cnDeviceKeywords = ["huawei", "harmony", "honor", "xiaomi", "miui", "redmi", "oppo", "vivo"]
        let sDevice = cnDeviceKeywords.contains(where: { uaLower.contains($0) }) ? 6 : 0

        let sIntl: Int
        if intlLower.hasPrefix("zh-cn") || intlLower.hasPrefix("zh-hans") {
            sIntl = 4
        } else if intlLower.hasPrefix("zh-hk") || intlLower.hasPrefix("zh-mo") {
            sIntl = 2
        } else {
            sIntl = 0
        }

        let sOffset = offset == 8 ? 2 : 0
        let sEmoji = cfg.emojiStyle.riskPoints

        let signals: [SignalScore] = [
            SignalScore(id: "timezone", titleZh: "系统时区", titleEn: "System Timezone", weight: 24, score: sTz, detail: tz),
            SignalScore(id: "language", titleZh: "浏览器语言", titleEn: "Browser Language", weight: 18, score: sLang, detail: cfg.languages),
            SignalScore(id: "fonts", titleZh: "已安装中文字体", titleEn: "Chinese Fonts", weight: 14, score: sFonts, detail: cfg.isolateChineseFonts ? "Isolated" : "Visible"),
            SignalScore(id: "vendorFonts", titleZh: "国产厂商字体", titleEn: "Vendor Fonts", weight: 10, score: sVendorFonts, detail: cfg.isolateVendorFonts ? "Isolated" : "Visible"),
            SignalScore(id: "webrtcLeak", titleZh: "WebRTC IP 泄露", titleEn: "WebRTC Leak", weight: 10, score: sWebRTC, detail: cfg.blockWebRTC ? "Blocked" : "Allowed"),
            SignalScore(id: "cnBrowser", titleZh: "国产浏览器 / WebView", titleEn: "CN Browser / UA", weight: 8, score: sCnBrowser, detail: cfg.browserProfile.rawValue),
            SignalScore(id: "deviceVendor", titleZh: "国产品牌设备", titleEn: "CN Device Vendor", weight: 6, score: sDevice, detail: cfg.deviceBrand.rawValue),
            SignalScore(id: "intlLocale", titleZh: "Intl 区域设置", titleEn: "Intl Locale", weight: 4, score: sIntl, detail: cfg.intlLocale),
            SignalScore(id: "timezoneOffset", titleZh: "时区偏移", titleEn: "Timezone Offset", weight: 3, score: sOffset, detail: Self.formatUTCOffset(offset)),
            SignalScore(id: "emoji", titleZh: "Emoji 渲染风格", titleEn: "Emoji Style", weight: 3, score: sEmoji, detail: cfg.emojiStyle.rawValue)
        ]

        let total = min(100, signals.reduce(0) { $0 + $1.score })
        let tier: RiskTier
        if total >= 61 {
            tier = .high
        } else if total >= 31 {
            tier = .medium
        } else {
            tier = .low
        }
        return RiskAssessment(totalScore: total, tier: tier, signals: signals)
    }

    // MARK: - Resilient Dictionary Codec

    public func toDictionary() -> [String: Any] {
        [
            "enabled": enabled,
            "preset_key": presetKey,
            "base_region_key": baseRegionKey,
            "timezone": timezone,
            "languages": languages,
            "isolate_chinese_fonts": isolateChineseFonts,
            "isolate_vendor_fonts": isolateVendorFonts,
            "block_webrtc": blockWebRTC,
            "browser_profile": browserProfile.rawValue,
            "custom_ua": customUserAgent,
            "device_brand": deviceBrand.rawValue,
            "intl_locale": intlLocale,
            "auto_sync_offset": autoSyncOffset,
            "utc_offset_hours": utcOffsetHours,
            "emoji_style": emojiStyle.rawValue
        ]
    }

    public static func fromDictionary(_ dict: [String: Any]) -> AccountFingerprint? {
        let enabled = (dict["enabled"] as? Bool) ?? false
        let presetKey = (dict["preset_key"] as? String) ?? "off"
        let baseRegionKey = (dict["base_region_key"] as? String) ?? (FingerprintRegion(rawValue: presetKey)?.rawValue ?? "US")
        let timezone = (dict["timezone"] as? String) ?? "America/Los_Angeles"
        let languages = (dict["languages"] as? String) ?? "en-US, en"
        let isolateChineseFonts = (dict["isolate_chinese_fonts"] as? Bool) ?? true
        let isolateVendorFonts = (dict["isolate_vendor_fonts"] as? Bool) ?? true
        let blockWebRTC = (dict["block_webrtc"] as? Bool) ?? true
        let browserProfile = FingerprintBrowserProfile(rawValue: (dict["browser_profile"] as? String) ?? "") ?? .iphoneSafari
        let customUA = (dict["custom_ua"] as? String) ?? ""
        let deviceBrand = FingerprintDeviceBrand(rawValue: (dict["device_brand"] as? String) ?? "") ?? .appleIphone
        let intlLocale = (dict["intl_locale"] as? String) ?? "en-US"
        let autoSyncOffset = (dict["auto_sync_offset"] as? Bool) ?? true
        let utcOffsetHours: Int
        if let n = dict["utc_offset_hours"] as? Int {
            utcOffsetHours = n
        } else if let n = dict["utc_offset_hours"] as? NSNumber {
            utcOffsetHours = n.intValue
        } else {
            utcOffsetHours = Self.utcOffsetHours(forTimezone: timezone, fallback: -8)
        }
        let emojiStyle = FingerprintEmojiStyle(rawValue: (dict["emoji_style"] as? String) ?? "") ?? .apple
        var fp = AccountFingerprint(
            enabled: enabled,
            presetKey: presetKey,
            baseRegionKey: baseRegionKey,
            timezone: timezone,
            languages: languages,
            isolateChineseFonts: isolateChineseFonts,
            isolateVendorFonts: isolateVendorFonts,
            blockWebRTC: blockWebRTC,
            browserProfile: browserProfile,
            customUserAgent: customUA,
            deviceBrand: deviceBrand,
            intlLocale: intlLocale,
            autoSyncOffset: autoSyncOffset,
            utcOffsetHours: utcOffsetHours,
            emojiStyle: emojiStyle
        )
        if fp.enabled && fp.presetKey == "custom" {
            let base = fp.baseRegion
            if base != .cn && fp.isUsingSimplifiedChineseLanguage && !fp.isUsingRegionDefaultLanguage && fp.matchesPresetCoreSignals(Self.preset(for: base)) {
                fp.presetKey = base.rawValue
            }
        }
        return fp
    }
}
