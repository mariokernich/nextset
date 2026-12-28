import Foundation
import Observation
import OSLog

/// Platform services that react to the timer (Live Activity, notifications,
/// display sleep, background runtime on the watch …).
@MainActor
protocol TimerSideEffects: AnyObject {
    /// Called after every change of the timer or the settings.
    func timerStateDidChange(_ state: RestTimerState, settings: FeedbackSettings)
    /// Called when a rest reaches its end. `inTime` is `false` when the app
    /// only noticed the end later, e.g. after being suspended.
    func timerDidFinish(_ state: RestTimerState, settings: FeedbackSettings, inTime: Bool)
}

/// Recoverable action offered via a brief undo banner.
enum UndoAction: Equatable, Sendable {
    case timerSwitch(previous: RestTimerState, previousIdle: Int, switchedTo: String)
    case deletedPreset(preset: RestPreset, index: Int)
}

/// The app model shared by the iPhone and the Apple Watch app.
@MainActor
@Observable
final class TimerStore {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "TimerStore")

    private(set) var library: TimerLibrary
    private(set) var settings: FeedbackSettings
    private(set) var timer: RestTimerState
    /// Duration shown while no rest is running; adjustable with ±15 s.
    private(set) var idleSeconds: Int
    /// Seconds left while the final countdown runs, otherwise `nil`. Driven by
    /// the same events as the countdown haptics and sounds.
    private(set) var countdownSecondsLeft: Int?
    /// When the rest was last changed on this or the other device.
    private(set) var timerModifiedAt: Date
    /// Brief undo offer after switching mid-rest or deleting a preset.
    private(set) var undoAction: UndoAction?

    @ObservationIgnored let feedback: any FeedbackProviding
    @ObservationIgnored weak var sideEffects: TimerSideEffects?
    /// Set by the sync service to forward local edits to the other device.
    @ObservationIgnored var libraryDidChangeLocally: (@MainActor (TimerLibrary) -> Void)?
    /// Set by the sync service to mirror the rest on the other device.
    @ObservationIgnored var timerDidChangeLocally: (@MainActor (SharedTimer) -> Void)?
    /// Diagnostics: each countdown event as it is handled, e.g. "tick 3 +0.02s played".
    @ObservationIgnored var eventDidHappen: (@MainActor (String) -> Void)?

    @ObservationIgnored private let storage: Storage
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var autoResetTask: Task<Void, Never>?
    @ObservationIgnored private var undoTask: Task<Void, Never>?

    /// A finished rest falls back to idle after this long.
    static let overtimeLimit: TimeInterval = 15 * 60
    static let adjustStep = 15
    /// Guard against absurd future clock-skew poisoning local timestamps.
    private static let maxFutureSkew: TimeInterval = 24 * 60 * 60

    init(
        storage: Storage = Storage(),
        feedback: (any FeedbackProviding)? = nil,
        clock: @escaping () -> Date = { .now }
    ) {
        self.storage = storage
        self.feedback = feedback ?? FeedbackCoordinator()
        self.clock = clock

        let loadedLibrary: TimerLibrary
        switch storage.loadResult(TimerLibrary.self, key: .library) {
        case .loaded(let saved):
            loadedLibrary = saved.normalized()
        case .corrupted(let raw):
            storage.backupCorrupted(raw, for: .library)
            Self.logger.error("Corrupted library.v1 backed up before resetting to defaults")
            storage.save(TimerLibrary.standard, key: .library)
            loadedLibrary = .standard
        case .missing:
            // Stored right away, so the default timers keep their IDs across
            // launches (a running rest remembers which quick timer started it).
            storage.save(TimerLibrary.standard, key: .library)
            loadedLibrary = .standard
        }

        let loadedSettings: FeedbackSettings
        switch storage.loadResult(FeedbackSettings.self, key: .settings) {
        case .loaded(let saved):
            loadedSettings = saved.normalized()
        case .corrupted(let raw):
            storage.backupCorrupted(raw, for: .settings)
            Self.logger.error("Corrupted settings.v1 backed up before resetting to defaults")
            loadedSettings = FeedbackSettings()
        case .missing:
            loadedSettings = FeedbackSettings()
        }

        // Prefer the atomic `sharedTimer.v1` record; fall back to legacy separate keys.
        let loadedTimer: RestTimerState
        let loadedIdle: Int
        let loadedModifiedAt: Date
        switch storage.loadResult(SharedTimer.self, key: .sharedTimer) {
        case .loaded(let shared):
            loadedTimer = shared.timer
            loadedIdle = RestPreset.clamp(shared.idleSeconds)
            loadedModifiedAt = shared.modifiedAt
        case .corrupted(let raw):
            storage.backupCorrupted(raw, for: .sharedTimer)
            Self.logger.error("Corrupted sharedTimer.v1 backed up")
            loadedTimer = RestTimerState()
            loadedIdle = loadedLibrary.visibleQuickTimers[0].seconds
            loadedModifiedAt = .distantPast
        case .missing:
            let legacyTimer: RestTimerState
            switch storage.loadResult(RestTimerState.self, key: .timer) {
            case .loaded(let saved):
                legacyTimer = saved
            case .corrupted(let raw):
                storage.backupCorrupted(raw, for: .timer)
                legacyTimer = RestTimerState()
            case .missing:
                legacyTimer = RestTimerState()
            }
            loadedTimer = legacyTimer
            loadedIdle = legacyTimer.requestedSeconds > 0
                ? RestPreset.clamp(legacyTimer.requestedSeconds)
                : loadedLibrary.visibleQuickTimers[0].seconds
            loadedModifiedAt = storage.load(Date.self, key: .timerModifiedAt) ?? .distantPast
        }

        self.library = loadedLibrary
        self.settings = loadedSettings
        self.timer = loadedTimer
        self.idleSeconds = loadedIdle
        self.timerModifiedAt = loadedModifiedAt
        applyAccent()
    }

    /// The highlight colour of the app, synced along with the timers.
    var accent: AccentStyle { library.accent ?? .coral }

    private func applyAccent() {
        if AccentTheme.shared.style != accent { AccentTheme.shared.style = accent }
    }

    var sharedTimer: SharedTimer {
        SharedTimer(timer: timer, idleSeconds: idleSeconds, modifiedAt: timerModifiedAt)
    }

    // MARK: - Timer

    func start(_ preset: RestPreset) {
        start(seconds: preset.seconds, presetID: preset.id)
    }

    func start(seconds: Int, presetID: UUID? = nil) {
        // Guard against accidental double-taps resetting the already running preset.
        if timer.phase == .running, let presetID, timer.presetID == presetID {
            return
        }
        let previousTimer = timer
        let previousIdle = idleSeconds
        let wasActive = timer.isActive

        timer.start(seconds: seconds, presetID: presetID, now: clock())
        idleSeconds = timer.requestedSeconds
        feedback.timerStarted(settings)
        timerChanged()
        publishTimer()

        if wasActive {
            let label = DurationFormat.clock(timer.requestedSeconds)
            offerUndo(.timerSwitch(previous: previousTimer, previousIdle: previousIdle, switchedTo: label))
        }
    }

    /// The main button: start, pause or resume.
    func primaryAction() {
        let now = clock()
        switch timer.phase {
        case .idle, .finished:
            // The timer that ran last, if it still fits: of two timers with
            // the same duration, the repeated one stays highlighted.
            let previous = timer.presetID.flatMap(library.preset(withID:))
            let match = previous?.seconds == idleSeconds ? previous : library.allTimers.first { $0.seconds == idleSeconds }
            start(seconds: idleSeconds, presetID: match?.id)
        case .running:
            timer.pause(now: now)
            timerChanged()
            publishTimer()
        case .paused:
            timer.resume(now: now)
            timerChanged()
            publishTimer()
        }
    }

    /// Adds or removes time. While idle this changes the duration to start;
    /// after the end of a rest it returns to idle with the changed duration.
    func adjust(by seconds: Int) {
        let now = clock()
        if timer.isActive {
            if timer.adjust(by: TimeInterval(seconds), now: now) {
                didFinish(inTime: true)
            } else {
                timerChanged()
            }
        } else {
            let clamped = RestPreset.clamp(idleSeconds + seconds)
            guard clamped != idleSeconds || timer.phase == .finished else { return }
            idleSeconds = clamped
            if timer.phase == .finished {
                // "GO!" would hide the new duration.
                timer.reset()
                timerChanged()
            } else {
                saveSharedTimer()
            }
        }
        publishTimer()
    }

    /// Ends the rest early, e.g. when ready for the next set.
    func stop() {
        guard timer.phase != .idle else { return }
        feedback.stop()
        timer.reset()
        timerChanged()
        publishTimer()
    }

    /// Takes over a rest started, paused or ended on the other device.
    func applyRemoteTimer(_ remote: SharedTimer, now: Date? = nil) {
        let now = now ?? clock()
        guard remote.modifiedAt > timerModifiedAt else { return }
        // Prevent a severely skewed future clock from permanently poisoning local edits.
        let cappedModifiedAt = min(remote.modifiedAt, now.addingTimeInterval(Self.maxFutureSkew))
        timerModifiedAt = cappedModifiedAt
        let wasActive = timer.isActive
        timer = remote.timer
        idleSeconds = RestPreset.clamp(remote.idleSeconds)
        eventTask?.cancel()
        autoResetTask?.cancel()
        saveSharedTimer()
        if wasActive, timer.phase == .finished {
            // Ended early over there, e.g. with −15 s.
            didFinish(inTime: timer.overtime(at: now) < 3)
        } else {
            // Also catches a rest that has run out while the message was underway.
            refresh(now: now)
        }
    }

    /// Re-checks the timer after the app was in the background or relaunched.
    func refresh(now: Date? = nil) {
        let now = now ?? clock()
        switch timer.phase {
        case .running:
            // Not `end <= now`: built with the iOS 27.2 SDK, `Date.<=` is a new
            // symbol that iOS/watchOS 27.2 betas lack, and the app crashes.
            if let end = timer.endDate, end.timeIntervalSince(now) <= 0 {
                if now.timeIntervalSince(end) > Self.overtimeLimit {
                    // Over for so long that "GO!" would already be gone again.
                    timer.reset()
                    timerChanged()
                } else {
                    timer.finish(at: end)
                    didFinish(inTime: now.timeIntervalSince(end) < 3)
                }
                return
            }
        case .finished:
            if timer.overtime(at: now) > Self.overtimeLimit {
                timer.reset()
                saveSharedTimer()
            } else {
                scheduleAutoReset()
            }
        case .idle, .paused:
            break
        }
        updateCountdown(now: now)
        scheduleEvents()
        sideEffects?.timerStateDidChange(timer, settings: settings)
    }

    // MARK: - Undo

    func undo() {
        guard let action = undoAction else { return }
        dismissUndo()
        switch action {
        case .timerSwitch(let previous, let previousIdle, _):
            timer = previous
            idleSeconds = RestPreset.clamp(previousIdle)
            refresh()
            publishTimer()
        case .deletedPreset(let preset, let index):
            updateLibrary { library in
                guard !library.presets.contains(where: { $0.id == preset.id }),
                      library.presets.count < TimerLibrary.maxPresets else { return }
                let insertAt = min(max(0, index), library.presets.count)
                library.presets.insert(preset, at: insertAt)
            }
        }
    }

    func dismissUndo() {
        undoTask?.cancel()
        undoTask = nil
        undoAction = nil
    }

    private func offerUndo(_ action: UndoAction) {
        undoTask?.cancel()
        undoAction = action
        undoTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(4))
            } catch {
                return
            }
            self?.undoAction = nil
            self?.undoTask = nil
        }
    }

    // MARK: - Library & settings

    func deletePreset(id: UUID) {
        guard let index = library.presets.firstIndex(where: { $0.id == id }) else { return }
        let removed = library.presets[index]
        updateLibrary { $0.presets.removeAll { $0.id == id } }
        offerUndo(.deletedPreset(preset: removed, index: index))
    }

    func deletePresets(at offsets: IndexSet) {
        let deleted = offsets.compactMap { index -> (RestPreset, Int)? in
            library.presets.indices.contains(index) ? (library.presets[index], index) : nil
        }
        updateLibrary { $0.presets.remove(atOffsets: offsets) }
        if let first = deleted.first {
            offerUndo(.deletedPreset(preset: first.0, index: first.1))
        }
    }

    func updateLibrary(_ change: (inout TimerLibrary) -> Void) {
        var copy = library
        change(&copy)
        copy = copy.normalized()
        guard copy != library else { return }
        // Later than the timers it is based on, even if the other device's
        // clock is ahead: otherwise the other device would ignore this edit.
        copy.modifiedAt = max(clock(), library.modifiedAt.addingTimeInterval(0.001))
        let accentChanged = copy.accent != library.accent
        library = copy
        storage.save(copy, key: .library)
        applyAccent()
        // The Live Activity shows the colour, too.
        if accentChanged { sideEffects?.timerStateDidChange(timer, settings: settings) }
        libraryDidChangeLocally?(copy)
    }

    /// Applies timers edited on the other device if they are newer.
    func applyRemoteLibrary(_ remote: TimerLibrary) {
        guard remote.modifiedAt > library.modifiedAt else { return }
        var normalized = remote.normalized()
        normalized.modifiedAt = min(normalized.modifiedAt, clock().addingTimeInterval(Self.maxFutureSkew))
        // From a version without colours: keep the one chosen here.
        normalized.accent = normalized.accent ?? library.accent
        library = normalized
        storage.save(library, key: .library)
        applyAccent()
    }

    func updateSettings(_ change: (inout FeedbackSettings) -> Void) {
        var copy = settings
        change(&copy)
        copy = copy.normalized()
        guard copy != settings else { return }
        let countdownChanged = copy.countdownSeconds != settings.countdownSeconds
        settings = copy
        storage.save(copy, key: .settings)
        if countdownChanged {
            updateCountdown()
            scheduleEvents()
        }
        sideEffects?.timerStateDidChange(timer, settings: settings)
    }

    // MARK: - Internals

    private func timerChanged() {
        autoResetTask?.cancel()
        updateCountdown()
        saveSharedTimer()
        scheduleEvents()
        sideEffects?.timerStateDidChange(timer, settings: settings)
    }

    private func updateCountdown(now: Date? = nil) {
        let now = now ?? clock()
        let seconds = timer.displayedSeconds(at: now)
        let inCountdown = timer.phase == .running && seconds > 0 && seconds <= settings.countdownSeconds
        countdownSecondsLeft = inCountdown ? seconds : nil
    }

    private func didFinish(inTime: Bool) {
        eventTask?.cancel()
        countdownSecondsLeft = nil
        if inTime { feedback.finished(settings) }
        saveSharedTimer()
        sideEffects?.timerDidFinish(timer, settings: settings, inTime: inTime)
        scheduleAutoReset()
    }

    private func saveSharedTimer() {
        storage.save(sharedTimer, key: .sharedTimer)
    }

    /// Hands a change made on this device to the other one.
    private func publishTimer() {
        // Later than the state it is based on, even if the other device's
        // clock is ahead: otherwise the other device would ignore this change.
        timerModifiedAt = max(clock(), timerModifiedAt.addingTimeInterval(0.001))
        saveSharedTimer()
        timerDidChangeLocally?(sharedTimer)
    }

    /// Plays the countdown and ends the rest exactly on time while the app runs.
    private func scheduleEvents() {
        eventTask?.cancel()
        guard timer.phase == .running, let end = timer.endDate else { return }
        let events = CountdownPlan.events(endDate: end, countdownSeconds: settings.countdownSeconds, now: clock())
        eventTask = Task { [weak self] in
            for event in events {
                do {
                    try await PreciseSleep.until(event.date)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.handle(event)
            }
        }
    }

    /// Internal so unit tests can verify exact event handling & lateness cutoffs.
    func handle(_ event: TimerEvent) {
        // Negative while early, positive when the app was suspended and wakes late.
        let lateness = clock().timeIntervalSince(event.date)
        switch event {
        case .tick(let secondsLeft, _):
            countdownSecondsLeft = secondsLeft
            // Late but still within its second: better a slightly late tap
            // than none (the watch may wake the app late with the wrist down).
            let plays = lateness < 0.9
            if plays {
                feedback.countdownTick(secondsLeft: secondsLeft, settings: settings)
            }
            eventDidHappen?(String(format: "tick %d %+.2fs %@", secondsLeft, lateness, plays ? "played" : "skipped"))
        case .finish(let date):
            eventDidHappen?(String(format: "finish %+.2fs", lateness))
            guard timer.phase == .running else { return }
            timer.finish(at: date)
            didFinish(inTime: lateness < 3)
        }
    }

    private func scheduleAutoReset() {
        autoResetTask?.cancel()
        guard timer.phase == .finished else { return }
        let delay = max(0, Self.overtimeLimit - timer.overtime(at: clock()))
        autoResetTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self, self.timer.phase == .finished else { return }
            self.timer.reset()
            self.timerChanged()
        }
    }
}
