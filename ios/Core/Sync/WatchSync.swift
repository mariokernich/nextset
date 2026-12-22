import Foundation
import OSLog
import WatchConnectivity

/// Keeps iPhone and Apple Watch in step: the timer library and the running rest.
///
/// A rest started, paused, adjusted or ended on one device shows up on the
/// other one. Changes go out as a message right away while the other app is
/// reachable (from the watch this also wakes the iPhone app). The application
/// context carries the latest timers and rest as well, so an app that wasn't
/// running picks them up as soon as it starts. The newest change wins.
///
/// A device that still has the untouched default timers (e.g. a new watch)
/// also asks the other one for its timers. Otherwise its first edit would be
/// the newest library and replace the timers set up on the other device.
///
/// The watch also tells the iPhone which rest end it announces with its own
/// notification, so the iPhone leaves that one out (see `announceAlert`).
@MainActor
final class WatchSync: NSObject {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "WatchSync")

    private nonisolated static let libraryKey = "library"
    private nonisolated static let timerKey = "timer"
    private nonisolated static let requestKey = "requestLibrary"
    private nonisolated static let alertKey = "alertEnd"
    private nonisolated static let alertModifiedKey = "alertModifiedAt"

    private weak var store: TimerStore?
    /// The end of the rest this device announces itself (watch only).
    private var alertEnd: Date?
    private var alertModifiedAt: Date = .distantPast
    /// Latest received remote alert timestamp so a stale applicationContext never clears a newer alert.
    private(set) var remoteAlertModifiedAt: Date = .distantPast
    /// Cached encoded library bytes so rapid ±15 s ticks don't re-encode the whole library.
    private var cachedLibraryModifiedAt: Date = .distantPast
    private var cachedLibraryData: Data?
    /// Debounces rapid ±15 s adjustments while sending phase changes immediately.
    private var pendingTimerSend: Task<Void, Never>?
    private var lastSentPhase: RestTimerState.Phase?
    /// Called with the end of the rest the other device announces, or `nil`.
    var alertEndDidChangeRemotely: (@MainActor (Date?) -> Void)?

    func start(with store: TimerStore) {
        self.store = store
        store.libraryDidChangeLocally = { [weak self] _ in
            self?.updateContext()
        }
        store.timerDidChangeLocally = { [weak self] timer in
            self?.scheduleTimerSend(timer)
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The session is activated and the counterpart app is installed.
    private var canSend: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated else { return false }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return false }
        #endif
        return true
    }

    private func encodedLibrary(from store: TimerStore) -> Data? {
        guard store.library.modifiedAt > .distantPast else { return nil }
        if cachedLibraryModifiedAt == store.library.modifiedAt, let cachedLibraryData {
            return cachedLibraryData
        }
        guard let data = try? JSONEncoder().encode(store.library) else { return nil }
        cachedLibraryModifiedAt = store.library.modifiedAt
        cachedLibraryData = data
        return data
    }

    /// Replaces the application context with the current timers and rest.
    /// Called again once the session is activated.
    private func updateContext() {
        guard canSend, let store else { return }
        var context: [String: Any] = [:]
        if let data = encodedLibrary(from: store) {
            context[Self.libraryKey] = data
        }
        if store.timerModifiedAt > .distantPast, let data = try? JSONEncoder().encode(store.sharedTimer) {
            context[Self.timerKey] = data
        }
        #if os(watchOS)
        if alertModifiedAt > .distantPast {
            context[Self.alertKey] = Self.encode(alertEnd)
            context[Self.alertModifiedKey] = alertModifiedAt.timeIntervalSince1970
        }
        #endif
        guard !context.isEmpty else { return }
        do {
            try WCSession.default.updateApplicationContext(context)
        } catch {
            Self.logger.debug("updateApplicationContext failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func scheduleTimerSend(_ timer: SharedTimer) {
        pendingTimerSend?.cancel()
        let phaseChanged = lastSentPhase != timer.timer.phase
        lastSentPhase = timer.timer.phase
        if phaseChanged {
            send(timer)
            return
        }
        // Coalesce rapid ±15 s taps into one Bluetooth message + context write.
        pendingTimerSend = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }
            self?.send(timer)
        }
    }

    private func send(_ timer: SharedTimer) {
        updateContext()
        guard canSend, WCSession.default.isReachable,
              let data = try? JSONEncoder().encode(timer) else { return }
        // Without a reply handler: the context above covers a failed delivery.
        WCSession.default.sendMessage([Self.timerKey: data], replyHandler: nil) { error in
            Self.logger.debug("sendMessage(timer) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Tells the other device that this one announces the end of the rest
    /// ending at `end` itself, or no rest at all (`nil`).
    func announceAlert(end: Date?) {
        guard end != alertEnd else { return }
        alertEnd = end
        alertModifiedAt = max(.now, alertModifiedAt.addingTimeInterval(0.001))
        updateContext()
        guard canSend, WCSession.default.isReachable else { return }
        let payload: [String: Any] = [
            Self.alertKey: Self.encode(end),
            Self.alertModifiedKey: alertModifiedAt.timeIntervalSince1970,
        ]
        WCSession.default.sendMessage(payload, replyHandler: nil) { error in
            Self.logger.debug("sendMessage(alert) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Property lists have no optional: no rest is 0.
    private nonisolated static func encode(_ date: Date?) -> Double {
        date?.timeIntervalSince1970 ?? 0
    }

    private func sessionActivated(received context: [String: Any]) {
        receive(context)
        // Changes made before the activation, and timers for a freshly
        // installed counterpart.
        updateContext()
        requestLibraryIfUntouched()
    }

    /// Internal so unit tests can verify alert timestamp ordering and payload decoding.
    func receive(_ payload: [String: Any]) {
        let decoder = JSONDecoder()
        if let data = payload[Self.libraryKey] as? Data,
           let library = try? decoder.decode(TimerLibrary.self, from: data) {
            store?.applyRemoteLibrary(library)
        }
        if let data = payload[Self.timerKey] as? Data,
           let timer = try? decoder.decode(SharedTimer.self, from: data) {
            store?.applyRemoteTimer(timer)
        }
        if let value = payload[Self.alertKey] as? Double {
            let incomingTimestamp: Date
            if let modified = payload[Self.alertModifiedKey] as? Double, modified > 0 {
                incomingTimestamp = Date(timeIntervalSince1970: modified)
            } else {
                // Legacy watch build without alertModifiedAt: only accept if we haven't seen a newer stamped alert.
                incomingTimestamp = remoteAlertModifiedAt == .distantPast ? .now : .distantPast
            }
            guard incomingTimestamp >= remoteAlertModifiedAt else { return }
            remoteAlertModifiedAt = incomingTimestamp
            alertEndDidChangeRemotely?(value > 0 ? Date(timeIntervalSince1970: value) : nil)
        }
    }

    /// Asks the other device for its timers while this one has never had any
    /// but the defaults. On the watch this also wakes the iPhone app.
    private func requestLibraryIfUntouched() {
        guard let store, store.library.modifiedAt == .distantPast, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([Self.requestKey: true], replyHandler: { [weak self] reply in
            guard let data = reply[Self.libraryKey] as? Data else { return }
            Task { @MainActor in
                self?.receive([Self.libraryKey: data])
            }
        }, errorHandler: { error in
            Self.logger.debug("requestLibraryIfUntouched failed: \(error.localizedDescription, privacy: .public)")
        })
    }

    /// The reply to `requestLibraryIfUntouched()`: the timers, if they were ever edited.
    private func libraryReply() -> [String: Any] {
        guard let store, let data = encodedLibrary(from: store) else { return [:] }
        return [Self.libraryKey: data]
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            Self.logger.error("WCSession activation failed: \(error.localizedDescription, privacy: .public)")
        }
        guard activationState == .activated else { return }
        let context = Payload(session.receivedApplicationContext)
        Task { @MainActor in
            self.sessionActivated(received: context.value)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let context = Payload(applicationContext)
        Task { @MainActor in
            self.receive(context.value)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let message = Payload(message)
        Task { @MainActor in
            self.receive(message.value)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard message[Self.requestKey] != nil else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            replyHandler(self.libraryReply())
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.updateContext()
            self.requestLibraryIfUntouched()
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Happens when the user switches to another watch.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.updateContext()
        }
    }
    #endif
}

/// WatchConnectivity dictionaries only hold property-list values (here `Data`),
/// so they can safely cross to the main actor.
private struct Payload: @unchecked Sendable {
    let value: [String: Any]

    init(_ value: [String: Any]) {
        self.value = value
    }
}
