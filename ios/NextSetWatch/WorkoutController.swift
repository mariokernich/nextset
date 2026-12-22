import HealthKit
import Observation
import OSLog

/// Training mode: a strength training workout session for the whole workout.
///
/// While it runs, watchOS keeps the app running with the wrist down and
/// brings it back on screen when the wrist is raised, so every countdown tap
/// arrives and the next timer is always one tap away. Nothing is saved to
/// Health: the session runs without a workout builder.
@MainActor
@Observable
final class WorkoutController: NSObject {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "WorkoutController")

    /// Ends a forgotten training after this long without a running rest.
    static let idleLimit: Duration = .seconds(30 * 60)

    private(set) var isActive = false {
        didSet {
            if isActive != oldValue { activeDidChange?() }
        }
    }
    /// Called when the training starts or ends.
    @ObservationIgnored var activeDidChange: (@MainActor () -> Void)?
    private(set) var isStarting = false
    /// Shown when the training could not start.
    private(set) var problem: LocalizedStringResource?
    /// Prevents auto-start from endlessly retrying after user cancellation or denied HealthKit access.
    private(set) var autoStartSuppressed = false

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var idleTask: Task<Void, Never>?
    @ObservationIgnored private var isResting = false

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var shouldAutoStart: Bool {
        isAvailable && !isActive && !isStarting && !autoStartSuppressed
    }

    func start(manual: Bool = false) async {
        guard session == nil, !isStarting, isAvailable else { return }
        if manual {
            autoStartSuppressed = false
        }
        isStarting = true
        problem = nil
        do {
            // A workout session needs permission to write workouts, even though
            // none is saved.
            try await healthStore.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
            guard healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
                problem = "Allow NextSet to write workouts in the Health settings."
                autoStartSuppressed = true
                isStarting = false
                return
            }
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .traditionalStrengthTraining
            configuration.locationType = .indoor
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            session.delegate = self
            self.session = session
            session.prepare()
            session.startActivity(with: .now)
            // `isActive` flips to `true` only once the delegate reports `.running`,
            // keeping the extended runtime fallback alive until then.
        } catch {
            Self.logger.error("Failed to start workout session: \(error.localizedDescription, privacy: .public)")
            problem = "Training could not be started."
            autoStartSuppressed = true
            session = nil
            isActive = false
            isStarting = false
        }
    }

    func end(manual: Bool = false) {
        if manual {
            autoStartSuppressed = true
        }
        idleTask?.cancel()
        idleTask = nil
        guard let session else {
            isActive = false
            isStarting = false
            return
        }
        session.end()
    }

    /// Re-attaches to a workout session after an unexpected app crash or termination.
    func recoverActiveWorkout() {
        guard isAvailable else { return }
        Task {
            do {
                if let recovered = try await healthStore.recoverActiveWorkoutSession() {
                    recovered.delegate = self
                    self.session = recovered
                    self.isStarting = false
                    self.isActive = recovered.state == .running
                    self.timerDidChange(isResting: self.isResting)
                    Self.logger.info("Recovered active workout session")
                }
            } catch {
                Self.logger.error("Workout recovery failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Restarts the countdown to the automatic end while no rest is actively running.
    func timerDidChange(isResting: Bool) {
        self.isResting = isResting
        idleTask?.cancel()
        idleTask = nil
        guard isActive, !isResting else { return }
        idleTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.idleLimit)
            } catch {
                return
            }
            self?.end(manual: false)
        }
    }

    private func sessionDidStart(_ started: HKWorkoutSession) {
        guard started === session else { return }
        isStarting = false
        isActive = true
        timerDidChange(isResting: isResting)
    }

    private func sessionDidEnd(_ ended: HKWorkoutSession, failed: Bool) {
        guard ended === session else { return }
        session = nil
        isStarting = false
        isActive = false
        idleTask?.cancel()
        idleTask = nil
        if failed {
            autoStartSuppressed = true
        }
    }
}

extension WorkoutController: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        let box = SessionBox(workoutSession)
        if toState == .running {
            Task { @MainActor in
                self.sessionDidStart(box.value)
            }
            return
        }
        if toState == .stopped {
            // Stopped by the system, e.g. for another workout app.
            workoutSession.end()
        }
        guard toState == .ended else { return }
        Task { @MainActor in
            self.sessionDidEnd(box.value, failed: false)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Self.logger.error("Workout session failed: \(error.localizedDescription, privacy: .public)")
        let box = SessionBox(workoutSession)
        Task { @MainActor in
            self.sessionDidEnd(box.value, failed: true)
        }
    }
}

/// `HKWorkoutSession` is thread-safe; the box only carries it to the main actor.
private struct SessionBox: @unchecked Sendable {
    let value: HKWorkoutSession

    init(_ value: HKWorkoutSession) {
        self.value = value
    }
}
