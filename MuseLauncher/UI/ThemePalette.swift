import Foundation
import SwiftUI

/// Runtime bilingual strings matching upstream Android `values/strings.xml` and `values-zh/strings.xml`.
public enum Strings {
    public static func t(_ zh: String, _ en: String, langPref: String) -> String {
        LocaleHelper.isChinese(pref: langPref) ? zh : en
    }

    public static func isZh(_ langPref: String) -> Bool {
        LocaleHelper.isChinese(pref: langPref)
    }
}

/// Switchable visual styles: keeps the original look as default, plus 4 Apple HIG styles.
public enum AppUIStyle: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case classicDefault = "default"
    case liquidGlass = "liquid_glass"
    case higClassic = "hig_classic"
    case cupertinoPro = "cupertino_pro"
    case applePaper = "apple_paper"

    public var id: String { rawValue }

    public static func normalize(_ raw: String?) -> AppUIStyle {
        guard let raw, let matched = AppUIStyle(rawValue: raw) else {
            return .classicDefault
        }
        return matched
    }

    public func displayName(zh: Bool) -> String {
        switch self {
        case .classicDefault: return zh ? "默认风格" : "Default"
        case .liquidGlass: return zh ? "Liquid Glass · 流光玻璃" : "Liquid Glass"
        case .higClassic: return zh ? "Apple HIG · 原生清雅" : "Apple HIG Classic"
        case .cupertinoPro: return zh ? "Cupertino Pro · 静谧工作台" : "Cupertino Pro"
        case .applePaper: return zh ? "Apple Paper · 温润极简" : "Apple Paper"
        }
    }

    public func shortName(zh: Bool) -> String {
        switch self {
        case .classicDefault: return zh ? "默认" : "Default"
        case .liquidGlass: return zh ? "流光玻璃" : "Liquid Glass"
        case .higClassic: return zh ? "原生清雅" : "HIG Classic"
        case .cupertinoPro: return zh ? "静谧工作台" : "Cupertino Pro"
        case .applePaper: return zh ? "温润极简" : "Apple Paper"
        }
    }

    public func summary(zh: Bool) -> String {
        switch self {
        case .classicDefault:
            return zh ? "保留原版经典视觉与紧凑边距，与浅色/深色主题自动联动。" : "Original visual layout and compact spacing with light and dark theme support."
        case .liquidGlass:
            return zh ? "高通透功能层玻璃与 0.5pt 镜面高光细节，全高磨砂抽屉，系统蓝强调。" : "Translucent functional-layer glass with 0.5pt specular accents and full-height frosted drawer."
        case .higClassic:
            return zh ? "对齐 iOS 设置/备忘录体系，纯色差分组卡片、零多余描边与高对比磨砂栏。" : "Faithful to iOS Settings with borderless tonal grouped cards and regular material bars."
        case .cupertinoPro:
            return zh ? "钛灰中性底与苹果靛蓝强调色，紧凑信息密度与等宽域名排版，专注效率。" : "Cool titanium neutrals, indigo accent, tighter density, and monospaced host metadata."
        case .applePaper:
            return zh ? "暖白/暖炭底色与苹果深青强调色，大留白与 20pt 柔和圆角，编排式待选页。" : "Warm paper surfaces, deep teal accent, 20pt rounded cards, and editorial start layout."
        }
    }
}

/// Semantic light & dark color, geometry, material, and motion palette.
public struct ThemePalette {
    public let style: AppUIStyle
    public let isDark: Bool

    // Existing public properties (kept intact for full backward compatibility)
    public let bg: Color
    public let chatBg: Color
    public let railBg: Color
    public let drawerBg: Color
    public let cardBg: Color
    public let textPrimary: Color
    public let textMuted: Color
    public let textDim: Color
    public let iconPrimary: Color
    public let iconGray: Color
    public let iconSearch: Color
    public let blue: Color
    public let green: Color
    public let yellow: Color
    public let line: Color
    public let rowPressed: Color
    public let rowActive: Color
    public let inputBg: Color
    public let btnGray: Color
    public let btnGrayText: Color
    public let dotOff: Color
    public let delBtnBg: Color
    public let fabBg: Color
    public let fabStroke: Color
    public let fabText: Color

    // Extended semantic tokens for Apple HIG styles
    public let accentText: Color
    public let fillSecondary: Color
    public let fillTertiary: Color
    public let groupedBg: Color
    public let guideLine: Color
    public let scrim: Color
    public let controlRadius: CGFloat
    public let cardRadius: CGFloat
    public let sheetRadius: CGFloat
    public let drawerInset: CGFloat
    public let drawerCornerRadius: CGFloat
    public let cardStrokeWidth: CGFloat
    public let rowVerticalPadding: CGFloat
    public let usesGlassChrome: Bool
    public let usesMonospacedMeta: Bool
    public let usesEditorialStartHeader: Bool
    public let glassTintOpacity: Double
    public let specularTopOpacity: Double
    public let springResponse: Double
    public let springDamping: Double
    public let shadowOpacity: Double

    public func springAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeInOut(duration: 0.14)
            : .spring(response: springResponse, dampingFraction: springDamping)
    }

    public static let light = ThemePalette(
        style: .classicDefault,
        isDark: false,
        bg: Color(hex: 0xF2F4F7),
        chatBg: Color(hex: 0xFCFCFC),
        railBg: Color(hex: 0xEFF1F5),
        drawerBg: Color(hex: 0xF7F8FA),
        cardBg: Color(hex: 0xFFFFFF),
        textPrimary: Color(hex: 0x17191E),
        textMuted: Color(hex: 0x5F6672),
        textDim: Color(hex: 0x8C93A0),
        iconPrimary: Color(hex: 0x4A515C),
        iconGray: Color(hex: 0x6B7280),
        iconSearch: Color(hex: 0x8A919E),
        blue: Color(hex: 0x2F7CF6),
        green: Color(hex: 0x28B44D),
        yellow: Color(hex: 0xF5B800),
        line: Color(hex: 0xDCE1E8),
        rowPressed: Color(hex: 0xE5E9F0),
        rowActive: Color(hex: 0xE3EEFF),
        inputBg: Color(hex: 0xFFFFFF),
        btnGray: Color(hex: 0xE6EAF0),
        btnGrayText: Color(hex: 0x2C323C),
        dotOff: Color(hex: 0xB8BFC9),
        delBtnBg: Color(hex: 0xD63B46),
        fabBg: Color(hex: 0xFFFFFF, opacity: 0.96),
        fabStroke: Color(hex: 0x2F7CF6),
        fabText: Color(hex: 0x17191E),
        accentText: .white,
        fillSecondary: Color(hex: 0xE6EAF0),
        fillTertiary: Color(hex: 0xEEF1F6),
        groupedBg: Color(hex: 0xFFFFFF),
        guideLine: Color(hex: 0x2F7CF6, opacity: 0.28),
        scrim: Color.black.opacity(0.36),
        controlRadius: 10,
        cardRadius: 14,
        sheetRadius: 20,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 1.0,
        rowVerticalPadding: 8,
        usesGlassChrome: false,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 1.0,
        specularTopOpacity: 0,
        springResponse: 0.25,
        springDamping: 0.88,
        shadowOpacity: 0.14
    )

    public static let dark = ThemePalette(
        style: .classicDefault,
        isDark: true,
        bg: Color(hex: 0x0D0E11),
        chatBg: Color(hex: 0x121316),
        railBg: Color(hex: 0x0F1114),
        drawerBg: Color(hex: 0x121419),
        cardBg: Color(hex: 0x1D1F24),
        textPrimary: Color(hex: 0xE9EBEE),
        textMuted: Color(hex: 0x8A9099),
        textDim: Color(hex: 0x686E78),
        iconPrimary: Color(hex: 0xAEB4BD),
        iconGray: Color(hex: 0x7D838C),
        iconSearch: Color(hex: 0x6F7680),
        blue: Color(hex: 0x3D7FFF),
        green: Color(hex: 0x34C759),
        yellow: Color(hex: 0xFFD000),
        line: Color(hex: 0x23262D),
        rowPressed: Color(hex: 0x191C22),
        rowActive: Color(hex: 0x1B2740),
        inputBg: Color(hex: 0x0F1114),
        btnGray: Color(hex: 0x22252C),
        btnGrayText: Color(hex: 0xD6DAE0),
        dotOff: Color(hex: 0x4A4F57),
        delBtnBg: Color(hex: 0x8C2F36),
        fabBg: Color(hex: 0x1A1F2A, opacity: 0.94),
        fabStroke: Color(hex: 0x3D7FFF),
        fabText: Color(hex: 0xE9EBEE),
        accentText: .white,
        fillSecondary: Color(hex: 0x22252C),
        fillTertiary: Color(hex: 0x1D1F24),
        groupedBg: Color(hex: 0x1D1F24),
        guideLine: Color(hex: 0x3D7FFF, opacity: 0.36),
        scrim: Color.black.opacity(0.42),
        controlRadius: 10,
        cardRadius: 14,
        sheetRadius: 20,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 1.0,
        rowVerticalPadding: 8,
        usesGlassChrome: false,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 1.0,
        specularTopOpacity: 0,
        springResponse: 0.25,
        springDamping: 0.88,
        shadowOpacity: 0.28
    )

    public static func palette(for style: AppUIStyle, isDark: Bool) -> ThemePalette {
        switch (style, isDark) {
        case (.classicDefault, false): return .light
        case (.classicDefault, true): return .dark
        case (.liquidGlass, false): return .liquidGlassLight
        case (.liquidGlass, true): return .liquidGlassDark
        case (.higClassic, false): return .higClassicLight
        case (.higClassic, true): return .higClassicDark
        case (.cupertinoPro, false): return .cupertinoProLight
        case (.cupertinoPro, true): return .cupertinoProDark
        case (.applePaper, false): return .applePaperLight
        case (.applePaper, true): return .applePaperDark
        }
    }

    // MARK: - A · Liquid Glass

    private static let liquidGlassLight = ThemePalette(
        style: .liquidGlass,
        isDark: false,
        bg: Color(hex: 0xF2F2F7),
        chatBg: Color(hex: 0xFFFFFF),
        railBg: Color(hex: 0xF8F9FC),
        drawerBg: Color(hex: 0xFFFFFF),
        cardBg: Color(hex: 0xFFFFFF),
        textPrimary: Color(hex: 0x000000),
        textMuted: Color(hex: 0x3C3C43, opacity: 0.64),
        textDim: Color(hex: 0x3C3C43, opacity: 0.36),
        iconPrimary: Color(hex: 0x1C1C1E),
        iconGray: Color(hex: 0x3C3C43, opacity: 0.64),
        iconSearch: Color(hex: 0x3C3C43, opacity: 0.50),
        blue: Color(hex: 0x007AFF),
        green: Color(hex: 0x34C759),
        yellow: Color(hex: 0xFF9500),
        line: Color(hex: 0x3C3C43, opacity: 0.22),
        rowPressed: Color(hex: 0x787880, opacity: 0.14),
        rowActive: Color(hex: 0x007AFF, opacity: 0.13),
        inputBg: Color(hex: 0xFFFFFF),
        btnGray: Color(hex: 0x787880, opacity: 0.14),
        btnGrayText: Color(hex: 0x000000),
        dotOff: Color(hex: 0x3C3C43, opacity: 0.32),
        delBtnBg: Color(hex: 0xFF3B30),
        fabBg: Color(hex: 0xFFFFFF, opacity: 0.80),
        fabStroke: Color(hex: 0xFFFFFF, opacity: 0.78),
        fabText: Color(hex: 0x007AFF),
        accentText: .white,
        fillSecondary: Color(hex: 0x787880, opacity: 0.14),
        fillTertiary: Color(hex: 0x767680, opacity: 0.10),
        groupedBg: Color(hex: 0xFFFFFF),
        guideLine: Color(hex: 0x007AFF, opacity: 0.26),
        scrim: Color(hex: 0x0F141E, opacity: 0.22),
        controlRadius: 12,
        cardRadius: 18,
        sheetRadius: 28,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 9,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.42,
        specularTopOpacity: 0.72,
        springResponse: 0.38,
        springDamping: 0.84,
        shadowOpacity: 0.14
    )

    private static let liquidGlassDark = ThemePalette(
        style: .liquidGlass,
        isDark: true,
        bg: Color(hex: 0x000000),
        chatBg: Color(hex: 0x0E0E11),
        railBg: Color(hex: 0x16161A),
        drawerBg: Color(hex: 0x1C1C20),
        cardBg: Color(hex: 0x1C1C1E),
        textPrimary: Color(hex: 0xFFFFFF),
        textMuted: Color(hex: 0xEBEBF5, opacity: 0.64),
        textDim: Color(hex: 0xEBEBF5, opacity: 0.34),
        iconPrimary: Color(hex: 0xF2F2F7),
        iconGray: Color(hex: 0xEBEBF5, opacity: 0.64),
        iconSearch: Color(hex: 0xEBEBF5, opacity: 0.46),
        blue: Color(hex: 0x0A84FF),
        green: Color(hex: 0x30D158),
        yellow: Color(hex: 0xFF9F0A),
        line: Color(hex: 0xEBEBF5, opacity: 0.14),
        rowPressed: Color(hex: 0x787880, opacity: 0.30),
        rowActive: Color(hex: 0x0A84FF, opacity: 0.22),
        inputBg: Color(hex: 0x1C1C1E),
        btnGray: Color(hex: 0x787880, opacity: 0.30),
        btnGrayText: Color(hex: 0xFFFFFF),
        dotOff: Color(hex: 0xEBEBF5, opacity: 0.30),
        delBtnBg: Color(hex: 0xFF453A),
        fabBg: Color(hex: 0x1C1C20, opacity: 0.72),
        fabStroke: Color.white.opacity(0.22),
        fabText: Color(hex: 0x0A84FF),
        accentText: .white,
        fillSecondary: Color(hex: 0x787880, opacity: 0.30),
        fillTertiary: Color(hex: 0x767680, opacity: 0.22),
        groupedBg: Color(hex: 0x242428),
        guideLine: Color(hex: 0x0A84FF, opacity: 0.38),
        scrim: Color.black.opacity(0.44),
        controlRadius: 12,
        cardRadius: 18,
        sheetRadius: 28,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 9,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.48,
        specularTopOpacity: 0.22,
        springResponse: 0.38,
        springDamping: 0.84,
        shadowOpacity: 0.42
    )

    // MARK: - B · Apple HIG Classic

    private static let higClassicLight = ThemePalette(
        style: .higClassic,
        isDark: false,
        bg: Color(hex: 0xF2F2F7),
        chatBg: Color(hex: 0xFFFFFF),
        railBg: Color(hex: 0xF9F9FB),
        drawerBg: Color(hex: 0xF2F2F7),
        cardBg: Color(hex: 0xFFFFFF),
        textPrimary: Color(hex: 0x000000),
        textMuted: Color(hex: 0x3C3C43, opacity: 0.60),
        textDim: Color(hex: 0x3C3C43, opacity: 0.32),
        iconPrimary: Color(hex: 0x1C1C1E),
        iconGray: Color(hex: 0x3C3C43, opacity: 0.60),
        iconSearch: Color(hex: 0x3C3C43, opacity: 0.50),
        blue: Color(hex: 0x007AFF),
        green: Color(hex: 0x34C759),
        yellow: Color(hex: 0xFF9500),
        line: Color(hex: 0x3C3C43, opacity: 0.29),
        rowPressed: Color(hex: 0x787880, opacity: 0.16),
        rowActive: Color(hex: 0x007AFF, opacity: 0.11),
        inputBg: Color(hex: 0xFFFFFF),
        btnGray: Color(hex: 0x787880, opacity: 0.16),
        btnGrayText: Color(hex: 0x000000),
        dotOff: Color(hex: 0x3C3C43, opacity: 0.30),
        delBtnBg: Color(hex: 0xFF3B30),
        fabBg: Color(hex: 0xF9F9FB, opacity: 0.94),
        fabStroke: Color(hex: 0x3C3C43, opacity: 0.20),
        fabText: Color(hex: 0x007AFF),
        accentText: .white,
        fillSecondary: Color(hex: 0x787880, opacity: 0.16),
        fillTertiary: Color(hex: 0x767680, opacity: 0.12),
        groupedBg: Color(hex: 0xFFFFFF),
        guideLine: Color(hex: 0x3C3C43, opacity: 0.22),
        scrim: Color.black.opacity(0.26),
        controlRadius: 10,
        cardRadius: 16,
        sheetRadius: 24,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0,
        rowVerticalPadding: 10,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.78,
        specularTopOpacity: 0,
        springResponse: 0.34,
        springDamping: 0.88,
        shadowOpacity: 0.12
    )

    private static let higClassicDark = ThemePalette(
        style: .higClassic,
        isDark: true,
        bg: Color(hex: 0x000000),
        chatBg: Color(hex: 0x0C0C0E),
        railBg: Color(hex: 0x1C1C1E),
        drawerBg: Color(hex: 0x0C0C0E),
        cardBg: Color(hex: 0x1C1C1E),
        textPrimary: Color(hex: 0xFFFFFF),
        textMuted: Color(hex: 0xEBEBF5, opacity: 0.60),
        textDim: Color(hex: 0xEBEBF5, opacity: 0.32),
        iconPrimary: Color(hex: 0xF2F2F7),
        iconGray: Color(hex: 0xEBEBF5, opacity: 0.60),
        iconSearch: Color(hex: 0xEBEBF5, opacity: 0.44),
        blue: Color(hex: 0x0A84FF),
        green: Color(hex: 0x30D158),
        yellow: Color(hex: 0xFF9F0A),
        line: Color(hex: 0x545458, opacity: 0.65),
        rowPressed: Color(hex: 0x787880, opacity: 0.32),
        rowActive: Color(hex: 0x0A84FF, opacity: 0.20),
        inputBg: Color(hex: 0x1C1C1E),
        btnGray: Color(hex: 0x787880, opacity: 0.32),
        btnGrayText: Color(hex: 0xFFFFFF),
        dotOff: Color(hex: 0xEBEBF5, opacity: 0.30),
        delBtnBg: Color(hex: 0xFF453A),
        fabBg: Color(hex: 0x1C1C1E, opacity: 0.92),
        fabStroke: Color(hex: 0x545458, opacity: 0.55),
        fabText: Color(hex: 0x0A84FF),
        accentText: .white,
        fillSecondary: Color(hex: 0x787880, opacity: 0.32),
        fillTertiary: Color(hex: 0x767680, opacity: 0.24),
        groupedBg: Color(hex: 0x1C1C1E),
        guideLine: Color(hex: 0xEBEBF5, opacity: 0.18),
        scrim: Color.black.opacity(0.50),
        controlRadius: 10,
        cardRadius: 16,
        sheetRadius: 24,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0,
        rowVerticalPadding: 10,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.80,
        specularTopOpacity: 0,
        springResponse: 0.34,
        springDamping: 0.88,
        shadowOpacity: 0.38
    )

    // MARK: - C · Cupertino Pro

    private static let cupertinoProLight = ThemePalette(
        style: .cupertinoPro,
        isDark: false,
        bg: Color(hex: 0xF5F5F7),
        chatBg: Color(hex: 0xFBFBFD),
        railBg: Color(hex: 0xEEEEF2),
        drawerBg: Color(hex: 0xF5F5F7),
        cardBg: Color(hex: 0xFFFFFF),
        textPrimary: Color(hex: 0x1D1D1F),
        textMuted: Color(hex: 0x6E6E73),
        textDim: Color(hex: 0x8E8E93),
        iconPrimary: Color(hex: 0x3A3A3C),
        iconGray: Color(hex: 0x6E6E73),
        iconSearch: Color(hex: 0x8E8E93),
        blue: Color(hex: 0x5856D6),
        green: Color(hex: 0x28A745),
        yellow: Color(hex: 0xD97706),
        line: Color(hex: 0x1D1D1F, opacity: 0.12),
        rowPressed: Color(hex: 0xE8E8ED),
        rowActive: Color(hex: 0x5856D6, opacity: 0.12),
        inputBg: Color(hex: 0xFFFFFF),
        btnGray: Color(hex: 0xE8E8ED),
        btnGrayText: Color(hex: 0x1D1D1F),
        dotOff: Color(hex: 0xAEAEB2),
        delBtnBg: Color(hex: 0xDC2626),
        fabBg: Color(hex: 0xF5F5F7, opacity: 0.90),
        fabStroke: Color(hex: 0x1D1D1F, opacity: 0.14),
        fabText: Color(hex: 0x5856D6),
        accentText: .white,
        fillSecondary: Color(hex: 0xE8E8ED),
        fillTertiary: Color(hex: 0xEFEEF2),
        groupedBg: Color(hex: 0xFFFFFF),
        guideLine: Color(hex: 0x5856D6, opacity: 0.28),
        scrim: Color(hex: 0x0B0B0D, opacity: 0.24),
        controlRadius: 10,
        cardRadius: 14,
        sheetRadius: 24,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 7,
        usesGlassChrome: true,
        usesMonospacedMeta: true,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.70,
        specularTopOpacity: 0.35,
        springResponse: 0.30,
        springDamping: 0.90,
        shadowOpacity: 0.10
    )

    private static let cupertinoProDark = ThemePalette(
        style: .cupertinoPro,
        isDark: true,
        bg: Color(hex: 0x0B0B0D),
        chatBg: Color(hex: 0x0E0E11),
        railBg: Color(hex: 0x111114),
        drawerBg: Color(hex: 0x141417),
        cardBg: Color(hex: 0x1C1C20),
        textPrimary: Color(hex: 0xF5F5F7),
        textMuted: Color(hex: 0x98989D),
        textDim: Color(hex: 0x6E6E73),
        iconPrimary: Color(hex: 0xD1D1D6),
        iconGray: Color(hex: 0x98989D),
        iconSearch: Color(hex: 0x6E6E73),
        blue: Color(hex: 0x5E5CE6),
        green: Color(hex: 0x30D158),
        yellow: Color(hex: 0xFF9F0A),
        line: Color.white.opacity(0.10),
        rowPressed: Color(hex: 0x2C2C31),
        rowActive: Color(hex: 0x5E5CE6, opacity: 0.22),
        inputBg: Color(hex: 0x161618),
        btnGray: Color(hex: 0x2C2C31),
        btnGrayText: Color(hex: 0xF5F5F7),
        dotOff: Color(hex: 0x545458),
        delBtnBg: Color(hex: 0xFF453A),
        fabBg: Color(hex: 0x161618, opacity: 0.90),
        fabStroke: Color.white.opacity(0.14),
        fabText: Color(hex: 0x5E5CE6),
        accentText: .white,
        fillSecondary: Color(hex: 0x2C2C31),
        fillTertiary: Color(hex: 0x222226),
        groupedBg: Color(hex: 0x1C1C20),
        guideLine: Color(hex: 0x5E5CE6, opacity: 0.42),
        scrim: Color.black.opacity(0.50),
        controlRadius: 10,
        cardRadius: 14,
        sheetRadius: 24,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 7,
        usesGlassChrome: true,
        usesMonospacedMeta: true,
        usesEditorialStartHeader: false,
        glassTintOpacity: 0.70,
        specularTopOpacity: 0.10,
        springResponse: 0.30,
        springDamping: 0.90,
        shadowOpacity: 0.36
    )

    // MARK: - D · Apple Paper

    private static let applePaperLight = ThemePalette(
        style: .applePaper,
        isDark: false,
        bg: Color(hex: 0xF6F5F1),
        chatBg: Color(hex: 0xFDFCFA),
        railBg: Color(hex: 0xF4F2EC),
        drawerBg: Color(hex: 0xFBFAF7),
        cardBg: Color(hex: 0xFFFFFF),
        textPrimary: Color(hex: 0x1F1E1B),
        textMuted: Color(hex: 0x68655E),
        textDim: Color(hex: 0x969289),
        iconPrimary: Color(hex: 0x45433D),
        iconGray: Color(hex: 0x68655E),
        iconSearch: Color(hex: 0x969289),
        blue: Color(hex: 0x007C89),
        green: Color(hex: 0x2C9E5B),
        yellow: Color(hex: 0xC98014),
        line: Color(hex: 0x1F1E1B, opacity: 0.11),
        rowPressed: Color(hex: 0xEDEBE4),
        rowActive: Color(hex: 0x007C89, opacity: 0.11),
        inputBg: Color(hex: 0xFFFFFF),
        btnGray: Color(hex: 0xEDEBE4),
        btnGrayText: Color(hex: 0x1F1E1B),
        dotOff: Color(hex: 0xB8B4AB),
        delBtnBg: Color(hex: 0xC93B32),
        fabBg: Color(hex: 0xFBFAF7, opacity: 0.88),
        fabStroke: Color(hex: 0x1F1E1B, opacity: 0.12),
        fabText: Color(hex: 0x007C89),
        accentText: .white,
        fillSecondary: Color(hex: 0xEDEBE4),
        fillTertiary: Color(hex: 0xF1EFE9),
        groupedBg: Color(hex: 0xFFFFFF),
        guideLine: Color(hex: 0x007C89, opacity: 0.25),
        scrim: Color(hex: 0x1F1E1B, opacity: 0.22),
        controlRadius: 12,
        cardRadius: 20,
        sheetRadius: 28,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 11,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: true,
        glassTintOpacity: 0.62,
        specularTopOpacity: 0.45,
        springResponse: 0.42,
        springDamping: 0.86,
        shadowOpacity: 0.10
    )

    private static let applePaperDark = ThemePalette(
        style: .applePaper,
        isDark: true,
        bg: Color(hex: 0x111110),
        chatBg: Color(hex: 0x151412),
        railBg: Color(hex: 0x161513),
        drawerBg: Color(hex: 0x1A1917),
        cardBg: Color(hex: 0x21201D),
        textPrimary: Color(hex: 0xF2EFE9),
        textMuted: Color(hex: 0xA19D94),
        textDim: Color(hex: 0x736F67),
        iconPrimary: Color(hex: 0xCFCBC2),
        iconGray: Color(hex: 0xA19D94),
        iconSearch: Color(hex: 0x736F67),
        blue: Color(hex: 0x40C8E0),
        green: Color(hex: 0x42BE73),
        yellow: Color(hex: 0xE2A23B),
        line: Color(hex: 0xF2EFE9, opacity: 0.10),
        rowPressed: Color(hex: 0x2E2C28),
        rowActive: Color(hex: 0x40C8E0, opacity: 0.16),
        inputBg: Color(hex: 0x1C1B19),
        btnGray: Color(hex: 0x2E2C28),
        btnGrayText: Color(hex: 0xF2EFE9),
        dotOff: Color(hex: 0x5C5952),
        delBtnBg: Color(hex: 0xE5645B),
        fabBg: Color(hex: 0x1A1917, opacity: 0.88),
        fabStroke: Color(hex: 0xF2EFE9, opacity: 0.14),
        fabText: Color(hex: 0x40C8E0),
        accentText: Color(hex: 0x0D1618),
        fillSecondary: Color(hex: 0x2E2C28),
        fillTertiary: Color(hex: 0x262522),
        groupedBg: Color(hex: 0x21201D),
        guideLine: Color(hex: 0x40C8E0, opacity: 0.34),
        scrim: Color.black.opacity(0.46),
        controlRadius: 12,
        cardRadius: 20,
        sheetRadius: 28,
        drawerInset: 0,
        drawerCornerRadius: 0,
        cardStrokeWidth: 0.5,
        rowVerticalPadding: 11,
        usesGlassChrome: true,
        usesMonospacedMeta: false,
        usesEditorialStartHeader: true,
        glassTintOpacity: 0.62,
        specularTopOpacity: 0.10,
        springResponse: 0.42,
        springDamping: 0.86,
        shadowOpacity: 0.38
    )
}

// MARK: - iOS 17-Safe Apple Chrome Helpers

public enum AppleChromeSurface {
    case rail
    case drawer
    case bar
    case floating
}

public struct AppleChromeBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    public let palette: ThemePalette
    public let surface: AppleChromeSurface
    public let ignoresSafeAreaEdges: Edge.Set

    public init(palette: ThemePalette, surface: AppleChromeSurface, ignoresSafeAreaEdges: Edge.Set = []) {
        self.palette = palette
        self.surface = surface
        self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
    }

    private var baseColor: Color {
        switch surface {
        case .rail: return palette.railBg
        case .drawer: return palette.drawerBg
        case .bar: return palette.drawerBg
        case .floating: return palette.fabBg
        }
    }

    public var body: some View {
        Group {
            if !palette.usesGlassChrome || reduceTransparency {
                baseColor
            } else {
                ZStack {
                    materialLayer
                    baseColor.opacity(palette.glassTintOpacity)
                }
            }
        }
        .ignoresSafeArea(edges: ignoresSafeAreaEdges)
    }

    @ViewBuilder
    private var materialLayer: some View {
        switch palette.style {
        case .liquidGlass, .applePaper:
            Rectangle().fill(.ultraThinMaterial)
        case .higClassic:
            Rectangle().fill(.regularMaterial)
        case .cupertinoPro:
            Rectangle().fill(.thinMaterial)
        case .classicDefault:
            baseColor
        }
    }
}

public struct AppleSpecularBorder: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    public let cornerRadius: CGFloat
    public let palette: ThemePalette
    public var isCapsule: Bool = false

    public init(cornerRadius: CGFloat, palette: ThemePalette, isCapsule: Bool = false) {
        self.cornerRadius = cornerRadius
        self.palette = palette
        self.isCapsule = isCapsule
    }

    public var body: some View {
        let useSpecular = palette.specularTopOpacity > 0 && !reduceTransparency
        if isCapsule {
            if useSpecular {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(palette.specularTopOpacity),
                                palette.line
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.6
                    )
            } else {
                Capsule().strokeBorder(palette.line, lineWidth: 0.6)
            }
        } else {
            if useSpecular {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(palette.specularTopOpacity),
                                palette.line
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.6
                    )
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 0.6)
            }
        }
    }
}

public struct ApplePressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.1) : .spring(response: 0.22, dampingFraction: 0.85),
                value: configuration.isPressed
            )
    }
}

public extension View {
    func appleSheetChrome(palette: ThemePalette) -> some View {
        self
            .tint(palette.blue)
            .presentationCornerRadius(palette.sheetRadius)
            .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    func appleFormSurface(palette: ThemePalette) -> some View {
        if palette.style == .classicDefault {
            self
        } else {
            self
                .scrollContentBackground(.hidden)
                .background(palette.bg)
        }
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}
