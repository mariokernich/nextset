#if DEBUG
import Foundation

/// Puts the app into a given state for screenshots, e.g. `-demo running`.
@MainActor
enum DemoMode {
    static var value: String? {
        UserDefaults.standard.string(forKey: "demo")
    }

    static var opensSettings: Bool {
        value == "settings"
    }

    private static var applied = false

    /// Applies the demo state once, when the app first becomes active.
    static func applyOnce(to store: TimerStore) {
        guard !applied else { return }
        applied = true
        apply(to: store)
    }

    private static func apply(to store: TimerStore) {
        guard let value else { return }
        // Avoid the notification permission prompt in screenshots. A long
        // countdown leaves room for a slow launch in the countdown screenshot.
        store.updateSettings {
            $0.notificationsEnabled = false
            $0.countdownSeconds = value == "countdown" ? 10 : FeedbackSettings().countdownSeconds
        }
        // `-demoAccent blue` for pictures in another colour.
        if let accent = UserDefaults.standard.string(forKey: "demoAccent").flatMap(AccentStyle.init) {
            store.updateLibrary { $0.accent = accent }
        }
        // `-demoLong YES`: twelve timers, long names and long durations.
        if UserDefaults.standard.bool(forKey: "demoLong") {
            store.updateLibrary {
                $0.quickTimers[0] = RestPreset(seconds: 90, name: "Rumänisches Kreuzheben 🏋️")
                $0.quickTimers[1] = RestPreset(seconds: 750)
                $0.presets = (0..<TimerLibrary.maxPresets).map {
                    RestPreset(seconds: 30 + 65 * $0, name: $0 % 3 == 0 ? "Schrägbankdrücken" : "")
                }
            }
        }
        switch value {
        case "running":
            store.start(store.library.visibleQuickTimers[0])
        case "countdown":
            // In its last seconds when the screenshot is taken: `-demoEnd`
            // is the Unix time at which the rest should end.
            let end = UserDefaults.standard.double(forKey: "demoEnd")
            store.start(seconds: end > 0 ? Int(end - Date.now.timeIntervalSince1970) : 7)
        case "paused":
            store.start(seconds: 150)
            store.primaryAction()
        case "finished":
            store.start(seconds: 30)
            store.adjust(by: -30)
        case "keep":
            // Keep whatever the last launch left behind (tests restoring).
            break
        default:
            store.stop()
        }
    }
}
#endif
