#if os(iOS)
import AppIntents
import Foundation

/// Actions invoked from interactive buttons on the Lock Screen / Dynamic Island Live Activity.
enum LiveActivityAction: Sendable {
    case togglePause
    case addFifteen
    case endRest
}

/// Bridges Live Activity button intents (compiled in both the app and widget extension)
/// to the host app's `TimerStore` when iOS executes the intent in the app process.
@MainActor
enum LiveActivityActionRouter {
    static var handle: (@MainActor (LiveActivityAction) -> Void)?
}

struct TogglePauseLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Rest"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        LiveActivityActionRouter.handle?(.togglePause)
        return .result()
    }
}

struct AddFifteenLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add 15 Seconds"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        LiveActivityActionRouter.handle?(.addFifteen)
        return .result()
    }
}

struct EndRestLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Rest"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        LiveActivityActionRouter.handle?(.endRest)
        return .result()
    }
}
#endif
