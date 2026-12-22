import AVFoundation
import OSLog

/// Plays the synthesised countdown sounds.
///
/// On iPhone the sounds mix with (and briefly duck) music from other apps, so
/// the countdown is audible over headphones in the gym.
@MainActor
final class SoundPlayer {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "SoundPlayer")

    private var cache: [String: Data] = [:]
    private var prewarmTasks: [SoundStyle: Task<Void, Never>] = [:]
    private var playing: [AVAudioPlayer] = []
    private var deactivateTask: Task<Void, Never>?
    private var deactivateDeadline: Date = .distantPast
    private var sessionObservers: [NSObjectProtocol] = []

    /// Testable hook for session activation / deactivation.
    var onSessionActiveChange: (@MainActor (Bool) -> Void)?

    init() {
        registerSessionObservers()
    }

    deinit {
        let center = NotificationCenter.default
        for observer in sessionObservers {
            center.removeObserver(observer)
        }
    }

    /// Synthesises both cues of `style` off the main actor so the first tick is never late.
    func prepare(_ style: SoundStyle) {
        let keys = [SoundCue.tick, .finish].map { Self.cacheKey(cue: $0, style: style) }
        if keys.allSatisfy({ cache[$0] != nil }) || prewarmTasks[style] != nil { return }
        prewarmTasks[style] = Task { [weak self] in
            let generated = await Task.detached(priority: .userInitiated) {
                (
                    tick: ToneSynth.wav(.tick, style: style),
                    finish: ToneSynth.wav(.finish, style: style)
                )
            }.value
            guard let self else { return }
            self.cache[Self.cacheKey(cue: .tick, style: style)] = generated.tick
            self.cache[Self.cacheKey(cue: .finish, style: style)] = generated.finish
            self.prewarmTasks[style] = nil
        }
    }

    func play(_ cue: SoundCue, style: SoundStyle) {
        if let wav = cache[Self.cacheKey(cue: cue, style: style)] {
            startPlayback(wav)
            return
        }
        // Generate off the main actor on cache miss to avoid blocking UI frames.
        Task { [weak self] in
            let wav = await Task.detached(priority: .userInitiated) {
                ToneSynth.wav(cue, style: style)
            }.value
            guard let self else { return }
            self.cache[Self.cacheKey(cue: cue, style: style)] = wav
            self.startPlayback(wav)
        }
    }

    /// Stops active players (e.g. before playing a new settings preview).
    func stopAll() {
        for player in playing {
            player.stop()
        }
        playing.removeAll()
    }

    private func startPlayback(_ wav: Data) {
        do {
            let player = try AVAudioPlayer(data: wav)
            activateSession()
            player.volume = 1
            player.prepareToPlay()
            player.play()
            playing.removeAll { !$0.isPlaying }
            playing.append(player)
            scheduleDeactivation(after: player.duration + Self.deactivationTail)
        } catch {
            Self.logger.error("Failed to play sound: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if os(iOS)
    /// Keep the session (and the ducking) alive between countdown ticks.
    static let deactivationTail: TimeInterval = 1.4
    #else
    /// watchOS holds back the app's haptics while its audio session is active,
    /// even with the watch muted: release it right after the sound.
    static let deactivationTail: TimeInterval = 0.1
    #endif

    private static func cacheKey(cue: SoundCue, style: SoundStyle) -> String {
        "\(style.rawValue).\(cue)"
    }

    private func activateSession() {
        deactivateTask?.cancel()
        deactivateTask = nil
        let session = AVAudioSession.sharedInstance()
        do {
            #if os(iOS)
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers, .duckOthers])
            #else
            // On the watch the sounds follow the silent mode of the device.
            try session.setCategory(.ambient, mode: .default, options: [])
            #endif
            try session.setActive(true)
            onSessionActiveChange?(true)
        } catch {
            Self.logger.error("Failed to activate audio session: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Computes the next deactivation deadline using the maximum of existing
    /// and incoming deadlines so a short overlapping sound never cuts short
    /// (or leaks) the deactivation of a longer running sound.
    static func nextDeadline(current: Date, now: Date, duration: TimeInterval) -> Date {
        max(current, now.addingTimeInterval(max(0.05, duration)))
    }

    private func scheduleDeactivation(after seconds: TimeInterval) {
        let now = Date.now
        deactivateDeadline = Self.nextDeadline(current: deactivateDeadline, now: now, duration: seconds)
        let delay = max(0.05, deactivateDeadline.timeIntervalSince(now))
        deactivateTask?.cancel()
        deactivateTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            self?.tryDeactivateSession()
        }
    }

    private func tryDeactivateSession() {
        playing.removeAll { !$0.isPlaying }
        if !playing.isEmpty {
            // A longer player is still running: reschedule instead of leaking the session.
            let remaining = playing.map { max(0.05, $0.duration - $0.currentTime) }.max() ?? 0.2
            deactivateDeadline = .distantPast
            scheduleDeactivation(after: remaining + Self.deactivationTail)
            return
        }
        deactivateDeadline = .distantPast
        deactivateTask = nil
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            onSessionActiveChange?(false)
        } catch {
            Self.logger.debug("Audio session deactivation skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func registerSessionObservers() {
        let center = NotificationCenter.default
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let type = typeValue.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            Task { @MainActor in
                guard let self, type == .began else { return }
                self.stopAll()
                self.deactivateTask?.cancel()
                self.deactivateDeadline = .distantPast
            }
        }

        let mediaReset = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                Self.logger.warning("Media services reset; clearing active players")
                self.stopAll()
                self.deactivateTask?.cancel()
                self.deactivateDeadline = .distantPast
            }
        }

        let routeChange = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { notification in
            let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Self.logger.debug("Audio route changed, reason=\(reasonValue ?? 0, privacy: .public)")
        }

        sessionObservers = [interruption, mediaReset, routeChange]
    }
}
