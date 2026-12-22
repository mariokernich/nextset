import Foundation
import Testing
@testable import NextSet

@Suite("Timer library")
struct TimerLibraryTests {
    @Test func standardLibraryHasTwoQuickTimers() {
        let library = TimerLibrary.standard
        #expect(library.visibleQuickTimers.map(\.seconds) == [90, 180])
        #expect(library.allTimers.count == 2 + library.presets.count)
    }

    @Test func hidingTheSecondQuickTimerKeepsItsValue() {
        var library = TimerLibrary.standard
        library.quickTimerCount = 1

        #expect(library.visibleQuickTimers.map(\.seconds) == [90])
        #expect(library.quickTimers.count == 2)
    }

    @Test func normalizationRepairsBrokenData() {
        let duplicateID = UUID()
        let broken = TimerLibrary(
            quickTimers: [RestPreset(id: duplicateID, seconds: 1)],
            quickTimerCount: 7,
            presets: [RestPreset(id: duplicateID, seconds: 60)] + (1..<20).map { RestPreset(seconds: 60 + $0) },
            modifiedAt: .now
        )
        let fixed = broken.normalized()

        #expect(fixed.quickTimers.count == 2)
        #expect(fixed.quickTimers[0].seconds == RestPreset.allowedRange.lowerBound)
        #expect(fixed.quickTimerCount == 2)
        #expect(fixed.presets.count == TimerLibrary.maxPresets)
        let allIDs = (fixed.quickTimers + fixed.presets).map(\.id)
        #expect(Set(allIDs).count == allIDs.count)
    }

    @Test func presetNameIsCappedAtMaxLength() {
        let huge = String(repeating: "A", count: 500)
        let preset = RestPreset(seconds: 90, name: "  \(huge)  ")
        #expect(preset.name.count == RestPreset.maxNameLength)
        #expect(preset.trimmedName.count == RestPreset.maxNameLength)
    }

    @Test func findsPresetsByID() {
        let library = TimerLibrary.standard
        let preset = library.presets[2]
        #expect(library.preset(withID: preset.id) == preset)
        #expect(library.preset(withID: UUID()) == nil)
    }

    @Test func settingsDecodeWithMissingKeysAndInvalidCountdown() throws {
        let json = Data(#"{"countdownSeconds": 99, "soundStyle": "unknown"}"#.utf8)
        let settings = try JSONDecoder().decode(FeedbackSettings.self, from: json)

        #expect(settings.countdownSeconds == 3)
        #expect(settings.soundStyle == .beep)
        #expect(settings.hapticsEnabled)
        #expect(settings.autoStartTraining)
    }

    @Test func legacyLibraryWithoutSchemaVersionDecodesCleanly() throws {
        let legacyJSON = """
        {
          "quickTimers": [{"id": "\(UUID().uuidString)", "seconds": 90, "name": "Bench"}],
          "quickTimerCount": 1,
          "presets": [],
          "modifiedAt": 100
        }
        """
        let decoded = try JSONDecoder().decode(TimerLibrary.self, from: Data(legacyJSON.utf8)).normalized()
        #expect(decoded.schemaVersion == TimerLibrary.currentSchemaVersion)
        #expect(decoded.quickTimers.count == 2)
        #expect(decoded.quickTimers[0].name == "Bench")
    }
}
