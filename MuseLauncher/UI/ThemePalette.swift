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

/// Exact light & dark color palette ported from upstream `values/colors.xml` and `values-night/colors.xml`.
public struct ThemePalette {
    public let isDark: Bool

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

    public static let light = ThemePalette(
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
        fabText: Color(hex: 0x17191E)
    )

    public static let dark = ThemePalette(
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
        fabText: Color(hex: 0xE9EBEE)
    )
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
