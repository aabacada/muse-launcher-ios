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

/// Semantic light & dark color, geometry, and motion palette (default classic style).
public struct ThemePalette {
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

    // Extended semantic tokens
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
}

// MARK: - Chrome Helpers

public enum AppleChromeSurface {
    case rail
    case drawer
    case bar
    case floating
}

public struct AppleChromeBackground: View {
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
        baseColor
            .ignoresSafeArea(edges: ignoresSafeAreaEdges)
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

    func appleFormSurface(palette: ThemePalette) -> some View {
        _ = palette
        return self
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
