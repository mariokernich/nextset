import UIKit

/// iPhone-specific reactions to the timer: display sleep, notification and
/// Live Activity.
@MainActor
final class PhoneServices: TimerSideEffects {
    /// Keep the display awake briefly on "GO!" so the next tap is ready,
    /// without leaving the OLED lit for the full 15-minute overtime window.
    static let finishedAwakeWindow: TimeInterval = 90

    private let notifications = RestNotifications()
    private let liveActivity = LiveActivityController()
    private var state = RestTimerState()
    private var settings = FeedbackSettings()
    private var finishedSleepTask: Task<Void, Never>?

    /// The end of the rest the watch announces on the wrist itself.
    var watchAlertEnd: Date? {
        didSet { updateNotification() }
    }

    init() {
        notifications.activate()
    }

    func timerStateDidChange(_ state: RestTimerState, settings: FeedbackSettings) {
        self.state = state
        self.settings = settings
        updateIdleTimer()
        updateNotification()
        liveActivity.update(for: state, enabled: settings.liveActivityEnabled)
    }

    func timerDidFinish(_ state: RestTimerState, settings: FeedbackSettings, inTime: Bool) {
        self.state = state
        self.settings = settings
        updateIdleTimer()
        ReviewPrompt.restDidFinish()
        let isActive = UIApplication.shared.applicationState == .active
        if isActive {
            // The app just played the end itself.
            notifications.cancel()
            notifications.clearDelivered()
        }
        liveActivity.finish(dismissImmediately: isActive)
    }

    func appDidBecomeActive() {
        notifications.clearDelivered()
        // The app shows "GO!" itself now.
        liveActivity.dismissFinished()
        updateIdleTimer()
    }

    /// Awake during the rest and briefly on "GO!" (up to `finishedAwakeWindow`).
    /// Never while paused: a forgotten pause would keep the screen on for good.
    private func updateIdleTimer() {
        finishedSleepTask?.cancel()
        finishedSleepTask = nil
        guard settings.keepScreenOn else {
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        switch state.phase {
        case .running:
            UIApplication.shared.isIdleTimerDisabled = true
        case .finished:
            let elapsed = state.overtime(at: .now)
            let remainingAwake = Self.finishedAwakeWindow - elapsed
            if remainingAwake > 0 {
                UIApplication.shared.isIdleTimerDisabled = true
                finishedSleepTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(remainingAwake))
                    } catch {
                        return
                    }
                    guard let self, self.state.phase == .finished else { return }
                    UIApplication.shared.isIdleTimerDisabled = false
                }
            } else {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        case .idle, .paused:
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func updateNotification() {
        // Only the exact rest: one changed here since is announced here again.
        let watchAnnounces = state.endDate.map { end in
            watchAlertEnd.map { abs($0.timeIntervalSince(end)) < 1 } ?? false
        } ?? false
        notifications.update(for: state, settings: settings, handledElsewhere: watchAnnounces)
    }
}
