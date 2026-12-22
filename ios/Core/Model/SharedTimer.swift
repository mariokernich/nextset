import Foundation

/// The rest as it is mirrored between iPhone and Apple Watch.
///
/// The rest is defined by absolute dates, so both devices count down on their
/// own once they share the same state. The newest `modifiedAt` wins.
struct SharedTimer: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var timer: RestTimerState
    /// Duration shown while no rest is running.
    var idleSeconds: Int
    var modifiedAt: Date

    init(
        timer: RestTimerState,
        idleSeconds: Int,
        modifiedAt: Date,
        schemaVersion: Int = SharedTimer.currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.timer = timer
        self.idleSeconds = RestPreset.clamp(idleSeconds)
        self.modifiedAt = modifiedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        timer = try container.decode(RestTimerState.self, forKey: .timer)
        idleSeconds = RestPreset.clamp(try container.decode(Int.self, forKey: .idleSeconds))
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }
}
