import Foundation
import Testing
@testable import NextSet

@Suite("Highlight colour", .serialized)
@MainActor
struct AccentStyleTests {
    /// WCAG contrast of two sRGB colours.
    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let value = Double((hex >> shift) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: AccentStyle.allCases)
    func everyToneIsReadable(style: AccentStyle) {
        let lightSurface: UInt32 = 0xF1EFED
        let darkCard: UInt32 = 0x2E2D2B
        // Large digits and rings.
        #expect(Self.contrast(style.base.light, lightSurface) >= 3)
        #expect(Self.contrast(style.base.dark, darkCard) >= 4.5)
        // Small text, and white (light) or ink (dark) on the colour.
        #expect(Self.contrast(style.text.light, lightSurface) >= 4.5)
        #expect(Self.contrast(style.text.light, 0xFFFFFF) >= 4.5)
        #expect(Self.contrast(style.text.dark, 0x171614) >= 4.5)
        // "Undo" on the banner, whose background is inverted.
        #expect(Self.contrast(style.text.light, 0xEFEEEB) >= 4.5)
        #expect(Self.contrast(style.text.dark, 0x1E1D1B) >= 4.5)
        // White symbols on switches and confirm buttons.
        #expect(Self.contrast(style.control.light, 0xFFFFFF) >= 4.5)
        #expect(Self.contrast(style.control.dark, 0xFFFFFF) >= 4.5)
    }

    @Test func everyColourHasItsIconInTheApp() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any])
        #expect(Set(alternates.keys) == Set(AccentStyle.allCases.compactMap(\.iconName)))
        #expect(AccentStyle.coral.iconName == nil)
    }

    private func makeStore() throws -> (TimerStore, Storage) {
        let storage = Storage(defaults: try #require(UserDefaults(suiteName: "accent-\(UUID().uuidString)")))
        return (TimerStore(storage: storage), storage)
    }

    @Test func choiceIsStoredAndReachesTheTheme() throws {
        let (store, storage) = try makeStore()
        #expect(store.accent == .coral)
        store.updateLibrary { $0.accent = .blue }
        #expect(AccentTheme.shared.style == .blue)
        #expect(TimerStore(storage: storage).accent == .blue)
        store.updateLibrary { $0.accent = .coral }
        #expect(AccentTheme.shared.style == .coral)
    }

    @Test func remoteChoiceIsTakenOverButAnOldVersionDoesNotResetIt() throws {
        let (store, _) = try makeStore()
        var remote = store.library
        remote.accent = .violet
        remote.modifiedAt = .now
        store.applyRemoteLibrary(remote)
        #expect(store.accent == .violet)

        remote.accent = nil
        remote.modifiedAt = .now.addingTimeInterval(1)
        store.applyRemoteLibrary(remote)
        #expect(store.accent == .violet)
        store.updateLibrary { $0.accent = .coral }
    }

    @Test func unknownColourKeepsTheTimers() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TimerLibrary.standard)) as? [String: Any])
        object["accent"] = "ultraviolet"
        let library = try JSONDecoder().decode(TimerLibrary.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(library.accent == nil)
        #expect(library.presets == TimerLibrary.standard.presets)
    }
}
