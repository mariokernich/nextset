import Observation
import SwiftUI

/// The colours to choose from for the highlight: the last seconds of a rest,
/// "GO!" on the watch, switches, and the ring in the logo and the app icon.
///
/// A fixed set instead of a free colour: every tone is checked for contrast
/// (`AccentStyleTests`), and every colour has its own app icon.
enum AccentStyle: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case coral
    case amber
    case green
    case blue
    case violet
    case pink

    struct Tone: Hashable, Sendable {
        let light: UInt32
        let dark: UInt32

        var color: Color { .adaptive(light: light, dark: dark) }
    }

    var id: String { rawValue }

    /// Large digits, rings and the logo: at least 3:1 on the background.
    var base: Tone {
        switch self {
        case .coral: Tone(light: 0xE0643C, dark: 0xFA8C58)
        case .amber: Tone(light: 0xB07A00, dark: 0xF5BC42)
        case .green: Tone(light: 0x2A9455, dark: 0x5FD08A)
        case .blue: Tone(light: 0x2F7BE0, dark: 0x74B2FF)
        case .violet: Tone(light: 0x8257E0, dark: 0xBAA0FF)
        case .pink: Tone(light: 0xDB4A86, dark: 0xFF8DB8)
        }
    }

    /// Small text and white on colour: at least 4.5:1.
    var text: Tone {
        switch self {
        case .coral: Tone(light: 0xB8431B, dark: 0xFA8C58)
        case .amber: Tone(light: 0x855800, dark: 0xF5BC42)
        case .green: Tone(light: 0x1B7040, dark: 0x5FD08A)
        case .blue: Tone(light: 0x1F5FBF, dark: 0x74B2FF)
        case .violet: Tone(light: 0x6A3CCB, dark: 0xBAA0FF)
        case .pink: Tone(light: 0xB02560, dark: 0xFF8DB8)
        }
    }

    /// Switches and confirm buttons, with white on top in both modes.
    var control: Tone {
        switch self {
        case .coral: Tone(light: 0xB8431B, dark: 0xC44A20)
        case .amber: Tone(light: 0x855800, dark: 0x946200)
        case .green: Tone(light: 0x1B7040, dark: 0x1F7A45)
        case .blue: Tone(light: 0x1F5FBF, dark: 0x2C68C4)
        case .violet: Tone(light: 0x6A3CCB, dark: 0x7448D6)
        case .pink: Tone(light: 0xB02560, dark: 0xBF3470)
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .coral: "Coral"
        case .amber: "Amber"
        case .green: "Green"
        case .blue: "Blue"
        case .violet: "Violet"
        case .pink: "Pink"
        }
    }

    /// Icon set in the asset catalog of the iPhone app, `nil` for the standard
    /// icon. Drawn by `Branding/build-icons.mjs`. The watch has no such icons:
    /// watchOS does not let an app change its icon.
    var iconName: String? {
        self == .coral ? nil : "AppIcon-\(rawValue.capitalized)"
    }
}

/// The colour in use. `Theme` reads it, so every view that uses a brand colour
/// follows a change by itself. Set by `TimerStore` on the main actor.
@Observable
final class AccentTheme: @unchecked Sendable {
    static let shared = AccentTheme()

    var style: AccentStyle = .coral

    private init() {}
}
