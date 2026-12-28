import Foundation
import Testing
@testable import NextSet

@MainActor
private final class SpyFeedback: FeedbackProviding {
    var startedCount = 0
    var ticks: [Int] = []
    var finishedCount = 0
    var previews: [SoundStyle] = []
    var hapticPreviewCount = 0
    var stopCount = 0

    func timerStarted(_ settings: FeedbackSettings) { startedCount += 1 }
    func countdownTick(secondsLeft: Int, settings: FeedbackSettings) { ticks.append(secondsLeft) }
    func finished(_ settings: FeedbackSettings) { finishedCount += 1 }
    func preview(_ style: SoundStyle) { previews.append(style) }
    func previewHaptics() { hapticPreviewCount += 1 }
    func stop() { stopCount += 1 }
}

@MainActor
private final class SpySideEffects: TimerSideEffects {
    var stateChanges: [RestTimerState.Phase] = []
    var finishInTime: [Bool] = []

    func timerStateDidChange(_ state: RestTimerState, settings: FeedbackSettings) {
        stateChanges.append(state.phase)
    }

    func timerDidFinish(_ state: RestTimerState, settings: FeedbackSettings, inTime: Bool) {
        finishInTime.append(inTime)
    }
}

@MainActor
@Suite("Audit & hardening")
struct StoreAuditTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "NextSetAuditTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    @Test func corruptedLibraryIsBackedUpInsteadOfSilentlyDestroyed() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let corruptBytes = Data("{not valid json".utf8)
        defaults.set(corruptBytes, forKey: Storage.Key.library.rawValue)

        let store = TimerStore(storage: Storage(defaults: defaults), feedback: SpyFeedback())
        #expect(store.library.quickTimers.count == 2)
        #expect(defaults.data(forKey: Storage.Key.library.corruptBackupKey) == corruptBytes)
    }

    @Test func idleSecondsSurvivesRelaunch() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let storage = Storage(defaults: defaults)
        let first = TimerStore(storage: storage, feedback: SpyFeedback())
        first.adjust(by: 15)
        let expected = first.idleSeconds

        let second = TimerStore(storage: storage, feedback: SpyFeedback())
        #expect(second.idleSeconds == expected)
    }

    @Test func retappingRunningPresetDoesNotResetRest() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var now = Date(timeIntervalSince1970: 1_000)
        let store = TimerStore(storage: Storage(defaults: defaults), feedback: SpyFeedback(), clock: { now })
        let quick = store.library.visibleQuickTimers[0]
        store.start(quick)
        let originalEnd = store.timer.endDate

        now = now.addingTimeInterval(40)
        store.start(quick)

        #expect(store.timer.endDate == originalEnd)
        #expect(store.undoAction == nil)
    }

    @Test func switchingPresetsMidRestOffersAndRestoresUndo() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var now = Date(timeIntervalSince1970: 2_000)
        let store = TimerStore(storage: Storage(defaults: defaults), feedback: SpyFeedback(), clock: { now })
        let first = store.library.visibleQuickTimers[0]
        let second = store.library.visibleQuickTimers[1]

        store.start(first)
        let originalEnd = store.timer.endDate

        now = now.addingTimeInterval(25)
        store.start(second)
        #expect(store.timer.presetID == second.id)
        #expect(store.undoAction != nil)

        store.undo()
        #expect(store.timer.presetID == first.id)
        #expect(store.timer.endDate == originalEnd)
        #expect(store.undoAction == nil)
    }

    @Test func deletingPresetOffersAndRestoresUndo() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = TimerStore(storage: Storage(defaults: defaults), feedback: SpyFeedback())
        let target = store.library.presets[2]
        let initialCount = store.library.presets.count

        store.deletePreset(id: target.id)
        #expect(store.library.presets.count == initialCount - 1)
        #expect(store.library.preset(withID: target.id) == nil)
        #expect(store.undoAction != nil)

        store.undo()
        #expect(store.library.presets.count == initialCount)
        #expect(store.library.presets[2] == target)
    }

    @Test func handlesCountdownTicksAndFinishWithLatenessCutoffs() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var now = Date(timeIntervalSince1970: 3_000)
        let feedback = SpyFeedback()
        let effects = SpySideEffects()
        let store = TimerStore(storage: Storage(defaults: defaults), feedback: feedback, clock: { now })
        store.sideEffects = effects
        store.start(seconds: 10)

        let end = store.timer.endDate!
        // On-time tick at 3 s remaining
        now = end.addingTimeInterval(-3.0 + 0.1)
        store.handle(.tick(secondsLeft: 3, date: end.addingTimeInterval(-3)))
        #expect(feedback.ticks == [3])

        // Late tick (> 0.9 s late) is skipped
        now = end.addingTimeInterval(-2.0 + 1.1)
        store.handle(.tick(secondsLeft: 2, date: end.addingTimeInterval(-2)))
        #expect(feedback.ticks == [3])

        // In-time finish (< 3 s late) plays finish cue & reports inTime = true
        now = end.addingTimeInterval(0.2)
        store.handle(.finish(date: end))
        #expect(store.timer.phase == .finished)
        #expect(feedback.finishedCount == 1)
        #expect(effects.finishInTime == [true])
    }

    @Test func applyRemoteTimerClampsIdleSecondsAndCapsFutureClockSkew() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let now = Date(timeIntervalSince1970: 5_000)
        let store = TimerStore(storage: Storage(defaults: defaults), feedback: SpyFeedback(), clock: { now })
        let farFuture = now.addingTimeInterval(100 * 86_400)
        var remote = SharedTimer(timer: RestTimerState(), idleSeconds: 99_999, modifiedAt: farFuture)
        remote.idleSeconds = -50

        store.applyRemoteTimer(remote, now: now)
        #expect(store.idleSeconds == RestPreset.allowedRange.lowerBound)
        #expect(store.timerModifiedAt <= now.addingTimeInterval(24 * 60 * 60))
    }

    @Test func watchSyncIgnoresStaleAlertAnnouncement() {
        let sync = WatchSync()
        var received: [Date?] = []
        sync.alertEndDidChangeRemotely = { received.append($0) }

        let end = Date(timeIntervalSince1970: 10_000)
        sync.receive(["alertEnd": end.timeIntervalSince1970, "alertModifiedAt": 200.0])
        // Older applicationContext arrives late with alertEnd = 0: must be ignored.
        sync.receive(["alertEnd": 0.0, "alertModifiedAt": 100.0])

        #expect(received.count == 1)
        #expect(received.first == end)
    }

    @Test func soundPlayerNextDeadlineNeverShortensLongerPlayback() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let longEnd = SoundPlayer.nextDeadline(current: .distantPast, now: t0, duration: 1.52 + 0.1)
        let afterShort = SoundPlayer.nextDeadline(current: longEnd, now: t0.addingTimeInterval(0.1), duration: 0.07 + 0.1)

        #expect(afterShort == longEnd)
    }

    @Test func reviewPromptRespectsDaysRestsAndIdlePhase() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let day0 = Date(timeIntervalSince1970: 100_000)
        let idle = RestTimerState()
        #expect(!ReviewPrompt.isDue(timer: idle, now: day0, defaults: defaults, version: "1.0.2"))

        for _ in 0..<ReviewPrompt.requiredRests {
            ReviewPrompt.restDidFinish(defaults: defaults)
        }
        // Not enough days yet
        #expect(!ReviewPrompt.isDue(timer: idle, now: day0.addingTimeInterval(2 * 86_400), defaults: defaults, version: "1.0.2"))

        // Running timer never prompts
        var running = RestTimerState()
        running.start(seconds: 60, now: day0.addingTimeInterval(4 * 86_400))
        #expect(!ReviewPrompt.isDue(timer: running, now: day0.addingTimeInterval(4 * 86_400), defaults: defaults, version: "1.0.2"))

        // "GO!" is still part of the rest
        var finished = running
        finished.finish(at: day0.addingTimeInterval(4 * 86_400))
        #expect(!ReviewPrompt.isDue(timer: finished, now: day0.addingTimeInterval(4 * 86_400), defaults: defaults, version: "1.0.2"))

        // Due when idle after >= 3 days and >= 10 rests
        #expect(ReviewPrompt.isDue(timer: idle, now: day0.addingTimeInterval(4 * 86_400), defaults: defaults, version: "1.0.2"))
        ReviewPrompt.didAsk(defaults: defaults, version: "1.0.2")
        #expect(!ReviewPrompt.isDue(timer: idle, now: day0.addingTimeInterval(5 * 86_400), defaults: defaults, version: "1.0.2"))
    }
}
