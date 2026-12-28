import ActivityKit
import Foundation
import OSLog

/// Shows the running rest on the Lock Screen and in the Dynamic Island.
///
/// The countdown itself is rendered by the system from the end date, so the
/// activity only needs updates when the user pauses or changes the time.
@MainActor
final class LiveActivityController {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "LiveActivity")

    private var activity: Activity<RestActivityAttributes>?
    /// Ended activities that still show "Next set" for a while.
    private var finished: [Activity<RestActivityAttributes>] = []
    /// Serialises all ActivityKit mutations so rapid `+15s -> End` taps never race.
    private var pendingWork: Task<Void, Never>?
    private var stateObservationTask: Task<Void, Never>?

    init() {
        // Adopt an activity from a previous launch and drop any extras.
        let existing = Activity<RestActivityAttributes>.activities
        let ongoing = existing.filter(\.isOngoing)
        activity = ongoing.first
        if let adopted = activity {
            observe(adopted)
        }
        let extraOngoing = Array(ongoing.dropFirst())
        finished = existing.filter { $0.activityState == .ended }
        if !extraOngoing.isEmpty {
            enqueue {
                for extra in extraOngoing {
                    await extra.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    func update(for state: RestTimerState, enabled: Bool) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            end()
            return
        }
        switch state.phase {
        case .running, .paused:
            dismissFinished()
            let content = Self.content(for: state)
            if let current = activity, current.isOngoing {
                enqueue {
                    await current.update(content)
                }
            } else {
                do {
                    let created = try Activity.request(attributes: RestActivityAttributes(), content: content)
                    activity = created
                    observe(created)
                } catch {
                    Self.logger.debug("Activity.request failed (expected if triggered in background): \(error.localizedDescription, privacy: .public)")
                }
            }
        case .finished:
            finish(dismissImmediately: false)
        case .idle:
            end()
        }
    }

    /// Shows "Next set" and removes the activity after a short while.
    func finish(dismissImmediately: Bool) {
        guard let current = activity else { return }
        activity = nil
        stateObservationTask?.cancel()
        stateObservationTask = nil
        var state = current.content.state
        state.isFinished = true
        state.pausedRemaining = nil
        let content = ActivityContent(state: state, staleDate: nil)
        let policy: ActivityUIDismissalPolicy = dismissImmediately ? .immediate : .after(.now.addingTimeInterval(120))
        if !dismissImmediately {
            finished.append(current)
        }
        enqueue {
            await current.end(content, dismissalPolicy: policy)
        }
    }

    /// Removes "Next set" once the user is back in the app or has moved on.
    func dismissFinished() {
        guard !finished.isEmpty else { return }
        let toDismiss = finished
        finished.removeAll()
        enqueue {
            for item in toDismiss {
                await item.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func end() {
        dismissFinished()
        guard let current = activity else { return }
        activity = nil
        stateObservationTask?.cancel()
        stateObservationTask = nil
        enqueue {
            await current.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func observe(_ target: Activity<RestActivityAttributes>) {
        stateObservationTask?.cancel()
        let id = target.id
        stateObservationTask = Task { [weak self] in
            for await state in target.activityStateUpdates {
                guard let self, !Task.isCancelled else { return }
                if state == .dismissed || state == .ended {
                    if self.activity?.id == id {
                        self.activity = nil
                    }
                    return
                }
            }
        }
    }

    private func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        let previous = pendingWork
        pendingWork = Task {
            await previous?.value
            await operation()
        }
    }

    private static func content(for state: RestTimerState) -> ActivityContent<RestActivityAttributes.ContentState> {
        let now = Date.now
        let remaining = state.remaining(at: now)
        let contentState = RestActivityAttributes.ContentState(
            endDate: now.addingTimeInterval(remaining),
            duration: state.duration,
            pausedRemaining: state.phase == .paused ? remaining : nil,
            accent: AccentTheme.shared.style
        )
        // Once stale, the widget switches to its "next set" look by itself,
        // even if the app is suspended at that moment.
        let staleDate = state.phase == .running ? contentState.endDate : nil
        return ActivityContent(state: contentState, staleDate: staleDate, relevanceScore: 100)
    }
}

private extension Activity {
    /// Still on screen as a rest. "Stale" once its end passed while the app
    /// was suspended; an update makes it current again.
    var isOngoing: Bool {
        activityState == .active || activityState == .stale
    }
}
