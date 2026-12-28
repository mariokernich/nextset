import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// NextSet's colours: graphite, white and glass for everything, the brand
/// colour only where it counts – the last seconds of a rest, "GO!" on the
/// watch, plus the ring in the logo. `AccentStyle` lists the choices.
/// Everything else comes from the system so the Liquid Glass surfaces can do
/// the work.
enum Theme {
    /// Rings, icons and highlights.
    static let accent = Color.adaptive(light: 0x2E2E2C, dark: 0xEFEEEB)
    /// Fill for prominent buttons.
    static let accentStrong = Color.adaptive(light: 0x1E1D1B, dark: 0xEFEEEB)
    /// Symbols on top of `accentStrong`.
    static let onAccentStrong = Color.adaptive(light: 0xFFFFFF, dark: 0x171614)
    /// Accent for small text, with enough contrast on light backgrounds.
    static let accentText = Color.adaptive(light: 0x393836, dark: 0xE9E8E5)
    /// Labels one step below the digits; the system's secondary colour only
    /// reaches 3.3:1 on the light glass, this one stays above 4.5:1.
    static let secondaryText = Color.adaptive(light: 0x5C5A56, dark: 0xB4B2AD)
    /// The brand colour the user chose, coral by default: large countdown
    /// digits/ring, the ring in the logo and the watch app's tint.
    static var brand: Color { AccentTheme.shared.style.base.color }
    /// WCAG AA variant for small text (overtime, badges, links) and white-on-brand surfaces in light mode.
    static var brandText: Color { AccentTheme.shared.style.text.color }
    /// Text on `accentStrong`, which is dark in light mode and the other way round.
    static var brandOnAccentStrong: Color {
        let tone = AccentTheme.shared.style.text
        return .adaptive(light: tone.dark, dark: tone.light)
    }
    /// Foreground over `brandText` surfaces: white in light, dark ink in dark mode.
    static let onBrand = Color.adaptive(light: 0xFFFFFF, dark: 0x171614)
    /// The last seconds of a rest (large ring & display digits).
    static var countdown: Color { brand }
    /// Switches and confirm buttons put white symbols/thumbs on the tint.
    static var controlTint: Color { AccentTheme.shared.style.control.color }
    /// Empty portion of the timer ring — visible from 1m in gym lighting.
    static let track = Color.adaptiveOpacity(light: 0x1E1D1B, lightAlpha: 0.15, dark: 0xEFEEEB, darkAlpha: 0.24)
    /// Crisp border highlighting the active quick timer or preset tile.
    static let activeBorder = accent.opacity(0.45)
    /// Calm neutral fill for secondary controls on Apple Watch.
    static let watchNeutral = Color(hex: 0x2C2B29)
    /// Opaque surface fallback when Reduce Transparency is enabled.
    static let opaqueSurface = Color.adaptive(light: 0xF4F3F1, dark: 0x121110)
    static let opaqueCard = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1B1A)

    /// MeshGradient stops for the iPhone backdrop.
    static let backdropLight: [UInt32] = [
        0xF0EEEB, 0xF7F7F5, 0xEFECE9,
        0xF4F3F1, 0xE8E6E3, 0xF1EEEC,
        0xFAFAF9, 0xF1F0EE, 0xF4F2F0,
    ]
    static let backdropDark: [UInt32] = [
        0x191817, 0x0E0D0C, 0x171615,
        0x121111, 0x201F1D, 0x151312,
        0x040404, 0x070707, 0x060605,
    ]
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// A colour that follows light and dark mode (the watch is always dark).
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #else
        Color(hex: dark)
        #endif
    }

    static func adaptiveOpacity(light: UInt32, lightAlpha: Double, dark: UInt32, darkAlpha: Double) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(Color(hex: dark, opacity: darkAlpha))
            }
            return UIColor(Color(hex: light, opacity: lightAlpha))
        })
        #else
        Color(hex: dark, opacity: darkAlpha)
        #endif
    }
}
