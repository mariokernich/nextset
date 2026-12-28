import Foundation

/// Decides when to ask for an App Store rating.
///
/// Only after the app has proven itself (enough finished rests over a few
/// days), at most once per version, and never in the middle of a rest. The
/// system shows the dialog at most three times a year and may skip it.
@MainActor
enum ReviewPrompt {
    static let requiredRests = 10
    static let requiredDays = 3

    /// Opens the App Store with the form for a written review.
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6816532963?action=write-review")!

    private enum Key {
        static let firstUse = "review.firstUse"
        static let finishedRests = "review.finishedRests"
        static let askedVersion = "review.askedVersion"
    }

    static func restDidFinish(defaults: UserDefaults = .standard) {
        defaults.set(defaults.integer(forKey: Key.finishedRests) + 1, forKey: Key.finishedRests)
    }

    /// Whether to ask now. Records the first use on the first call.
    static func isDue(
        timer: RestTimerState,
        now: Date = .now,
        defaults: UserDefaults = .standard,
        version: String = Bundle.main.shortVersion
    ) -> Bool {
        let firstUse = defaults.object(forKey: Key.firstUse) as? Date ?? {
            defaults.set(now, forKey: Key.firstUse)
            return now
        }()
        let days = now.timeIntervalSince(firstUse) / 86_400
        return timer.phase == .idle
            && days >= Double(requiredDays)
            && defaults.integer(forKey: Key.finishedRests) >= requiredRests
            && defaults.string(forKey: Key.askedVersion) != version
    }

    static func didAsk(defaults: UserDefaults = .standard, version: String = Bundle.main.shortVersion) {
        defaults.set(version, forKey: Key.askedVersion)
    }
}
