import SwiftUI
import UIKit

/// Selectable visual themes for CFA Study, including VS Code's
/// Material Theme Palenight High Contrast and Monkeytype's Ryujinscales.
enum AppTheme: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    case palenightHC = "palenightHC"
    case ryujinscales = "ryujinscales"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Institutional (Auto)"
        case .light: return "Institutional Light"
        case .dark: return "Institutional Dark"
        case .palenightHC: return "Palenight High Contrast"
        case .ryujinscales: return "Ryujinscales"
        }
    }

    var shortName: String {
        switch self {
        case .system: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        case .palenightHC: return "Palenight HC"
        case .ryujinscales: return "Ryujinscales"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .palenightHC, .ryujinscales: return .dark
        }
    }

    /// Preview swatch colors (canvas, surface, brand accent) for the theme picker.
    var swatchHexes: (UInt32, UInt32, UInt32) {
        switch self {
        case .system: return (0x0E1116, 0x161B22, 0x6FA8F5)
        case .light: return (0xF6F7F9, 0xFFFFFF, 0x0F346C)
        case .dark: return (0x0E1116, 0x161B22, 0x6FA8F5)
        case .palenightHC: return (0x1B1E2B, 0x292D3E, 0x80CBC4)
        case .ryujinscales: return (0x081426, 0xF17754, 0xFFE4BC)
        }
    }

    static var current: AppTheme {
        let raw = UserDefaults.standard.string(forKey: CFATheme.PrefKeys.appTheme) ?? AppTheme.system.rawValue
        return AppTheme(rawValue: raw) ?? .system
    }
}

/// V2 visual system — supports Institutional Calm (Auto/Light/Dark),
/// Material Theme Palenight High Contrast, and Monkeytype Ryujinscales.
enum CFATheme {

    enum Colors {
        private static func dynamic(light: UInt32, dark: UInt32, palenight: UInt32, ryujin: UInt32) -> Color {
            Color(uiColor: dynamicUIColor(light: light, dark: dark, palenight: palenight, ryujin: ryujin))
        }

        private static func dynamicUIColor(light: UInt32, dark: UInt32, palenight: UInt32, ryujin: UInt32) -> UIColor {
            UIColor { trait in
                switch AppTheme.current {
                case .palenightHC:
                    return uiColor(palenight)
                case .ryujinscales:
                    return uiColor(ryujin)
                case .light:
                    return uiColor(light)
                case .dark:
                    return uiColor(dark)
                case .system:
                    return trait.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light)
                }
            }
        }

        static func uiColor(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        }

        static func hex(_ hex: UInt32) -> Color { Color(uiColor: uiColor(hex)) }

        // Palenight HC: Canvas #1B1E2B · Surface #292D3E · Accent #80CBC4 · Correct #C3E88D · Error #FF5370
        // Ryujinscales: Canvas #081426 · Surface #0E1E36 · Accent #F17754 · Cream #FFE4BC · Correct #6FD08C · Error #F15B5B
        static let canvas = dynamic(light: 0xF6F7F9, dark: 0x0E1116, palenight: 0x1B1E2B, ryujin: 0x081426)
        static let surface = dynamic(light: 0xFFFFFF, dark: 0x161B22, palenight: 0x292D3E, ryujin: 0x0E1E36)
        static let surfaceElevated = dynamic(light: 0xF0F2F6, dark: 0x1E2530, palenight: 0x34394E, ryujin: 0x152845)
        static let diagramPaper = dynamic(light: 0xFFFFFF, dark: 0xECEFF4, palenight: 0xECEFF4, ryujin: 0xECEFF4)
        static let hairline = dynamic(light: 0xE2E6ED, dark: 0x2A323E, palenight: 0x434966, ryujin: 0x22385B)

        static let primaryTextUI = dynamicUIColor(light: 0x111827, dark: 0xEEF2F6, palenight: 0xEEFFFF, ryujin: 0xFFE4BC)

        static let brandPrimary = dynamic(light: 0x0F346C, dark: 0x6FA8F5, palenight: 0x80CBC4, ryujin: 0xF17754)
        static let brandTint = dynamic(light: 0xEBF2FC, dark: 0x17273F, palenight: 0x233A42, ryujin: 0x2D1E24)
        static let onBrand = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, palenight: 0x1B1E2B, ryujin: 0x081426)

        static let correct = dynamic(light: 0x198743, dark: 0x34C77B, palenight: 0xC3E88D, ryujin: 0x6FD08C)
        static let correctTint = dynamic(light: 0xEAF7EF, dark: 0x122B1E, palenight: 0x2A3828, ryujin: 0x102B26)

        static let incorrect = dynamic(light: 0xC82E2E, dark: 0xF46464, palenight: 0xFF5370, ryujin: 0xF15B5B)
        static let incorrectTint = dynamic(light: 0xFCEEEE, dark: 0x31181B, palenight: 0x3E222E, ryujin: 0x331722)

        static let warning = dynamic(light: 0xC96A09, dark: 0xF59E0B, palenight: 0xFFCB6B, ryujin: 0xFFE4BC)
        static let warningTint = dynamic(light: 0xFEF3E2, dark: 0x2F2312, palenight: 0x3B3324, ryujin: 0x2C2522)
    }

    enum Layout {
        static let maxReadingWidth: CGFloat = 660
        static let inspectorMinWidth: CGFloat = 280
        static let inspectorIdealWidth: CGFloat = 340
        static let inspectorMaxWidth: CGFloat = 640

        static let cardRadius: CGFloat = 16
        static let controlRadius: CGFloat = 12
        static let badgeRadius: CGFloat = 8
        static let paceBenchmarkSeconds: Int = 90 // 135 min / 90 Qs
    }

    enum PrefKeys {
        static let useSerifReading = "prefUseSerifReading"
        static let examDateEpoch = "prefExamDateEpoch"
        static let hasExamDate = "prefHasExamDate"
        static let appTheme = "prefAppTheme"
        static let selectedLevel = "prefSelectedLevel"
    }

    static func readingUIFont(style: UIFont.TextStyle, useSerif: Bool) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let size: CGFloat = (style == .body) ? max(16.5, base.pointSize) : base.pointSize
        if useSerif, let desc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style).withDesign(.serif) {
            return UIFont(descriptor: desc, size: size)
        }
        return UIFont.systemFont(ofSize: size, weight: .regular)
    }
}
