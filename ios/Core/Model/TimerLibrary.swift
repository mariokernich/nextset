import Foundation

/// The user's timers: one or two quick timers plus a list of further presets,
/// and the highlight colour.
///
/// The library is synced between iPhone and Apple Watch; the newest
/// `modifiedAt` wins.
struct TimerLibrary: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    /// Always holds two entries so the second one survives while hidden.
    var quickTimers: [RestPreset]
    /// How many quick timers are shown (1 or 2).
    var quickTimerCount: Int
    var presets: [RestPreset]
    /// The highlight colour, here so that the watch follows the iPhone.
    /// `nil` in data from before 1.0.3.
    var accent: AccentStyle?
    var modifiedAt: Date

    static let maxPresets = 12

    init(
        quickTimers: [RestPreset],
        quickTimerCount: Int,
        presets: [RestPreset],
        accent: AccentStyle? = nil,
        modifiedAt: Date,
        schemaVersion: Int = TimerLibrary.currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.quickTimers = quickTimers
        self.quickTimerCount = quickTimerCount
        self.presets = presets
        self.accent = accent
        self.modifiedAt = modifiedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        quickTimers = try container.decode([RestPreset].self, forKey: .quickTimers)
        quickTimerCount = try container.decode(Int.self, forKey: .quickTimerCount)
        presets = try container.decode([RestPreset].self, forKey: .presets)
        // A colour only a newer version knows must not cost the timers.
        accent = (try? container.decodeIfPresent(AccentStyle.self, forKey: .accent)) ?? nil
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }

    static let standard = TimerLibrary(
        quickTimers: [RestPreset(seconds: 90), RestPreset(seconds: 180)],
        quickTimerCount: 2,
        presets: [30, 45, 60, 120, 150, 240, 300].map { RestPreset(seconds: $0) },
        modifiedAt: .distantPast
    )

    var visibleQuickTimers: [RestPreset] {
        Array(quickTimers.prefix(max(1, min(quickTimerCount, quickTimers.count))))
    }

    /// Every timer that can be started, quick timers first.
    var allTimers: [RestPreset] {
        visibleQuickTimers + presets
    }

    func preset(withID id: UUID) -> RestPreset? {
        (quickTimers + presets).first { $0.id == id }
    }

    /// Repairs data that may come from an older version or a bad sync payload.
    func normalized() -> TimerLibrary {
        var copy = self
        copy.schemaVersion = max(1, copy.schemaVersion)
        let defaults = TimerLibrary.standard.quickTimers
        while copy.quickTimers.count < 2 {
            copy.quickTimers.append(defaults[copy.quickTimers.count])
        }
        copy.quickTimers = Array(copy.quickTimers.prefix(2))
        copy.quickTimerCount = min(max(copy.quickTimerCount, 1), 2)
        copy.presets = Array(copy.presets.prefix(Self.maxPresets))

        var seenIDs = Set<UUID>()
        func uniquePreset(_ preset: RestPreset) -> RestPreset {
            let id = seenIDs.insert(preset.id).inserted ? preset.id : UUID()
            return RestPreset(id: id, seconds: preset.seconds, name: preset.name)
        }

        copy.quickTimers = copy.quickTimers.map(uniquePreset)
        copy.presets = copy.presets.map(uniquePreset)
        return copy
    }
}
