import Foundation

/// Abstraction over haptics & audio so `TimerStore` can be tested deterministically.
@MainActor
protocol FeedbackProviding: AnyObject {
    func timerStarted(_ settings: FeedbackSettings)
    func countdownTick(secondsLeft: Int, settings: FeedbackSettings)
    func finished(_ settings: FeedbackSettings)
    func preview(_ style: SoundStyle)
    func previewHaptics()
    func stop()
}

/// Combines haptics and sounds according to the user's settings.
@MainActor
final class FeedbackCoordinator: FeedbackProviding {
    private let haptics = HapticPlayer()
    private let sounds = SoundPlayer()

    func timerStarted(_ settings: FeedbackSettings) {
        if settings.soundEnabled {
            sounds.prepare(settings.soundStyle)
        }
        if settings.hapticsEnabled {
            haptics.play(.start)
        }
    }

    func countdownTick(secondsLeft: Int, settings: FeedbackSettings) {
        if settings.hapticsEnabled {
            haptics.play(.tick)
        }
        if settings.soundEnabled {
            sounds.play(.tick, style: settings.soundStyle)
        }
    }

    func finished(_ settings: FeedbackSettings) {
        if settings.hapticsEnabled {
            haptics.play(.finish, soundPlaying: settings.soundEnabled)
        }
        if settings.soundEnabled {
            sounds.play(.finish, style: settings.soundStyle)
        }
    }

    /// Lets the user hear a sound style in the settings.
    func preview(_ style: SoundStyle) {
        sounds.stopAll()
        sounds.play(.finish, style: style)
    }

    /// Lets the user feel the finish haptic when turning haptics on in settings.
    func previewHaptics() {
        haptics.play(.start)
    }

    func stop() {
        haptics.stop()
    }
}
