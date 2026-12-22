import Foundation
import OSLog

enum HapticPattern {
    /// A rest was started.
    case start
    /// One of the last countdown seconds.
    case tick
    /// The rest is over.
    case finish
}

#if os(watchOS)
import WatchKit

@MainActor
final class HapticPlayer {
    private var finishTask: Task<Void, Never>?

    func play(_ pattern: HapticPattern, soundPlaying: Bool = true) {
        let device = WKInterfaceDevice.current()
        switch pattern {
        case .start:
            stop()
            device.play(.start)
        case .tick:
            device.play(.directionDown)
        case .finish:
            stop()
            device.play(.notification)
            // A second pulse makes the end unmistakable on the wrist. When a
            // sound plays, wait until it ends because watchOS holds back
            // haptics while the audio session is active.
            let delayMs = soundPlaying ? 1_800 : 450
            finishTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(delayMs))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                device.play(.notification)
                self?.finishTask = nil
            }
        }
    }

    func stop() {
        finishTask?.cancel()
        finishTask = nil
    }
}

#else
import CoreHaptics
import UIKit

/// Custom Core Haptics patterns: much stronger than the standard feedback
/// generators, so they are noticeable even with the phone on a bench.
@MainActor
final class HapticPlayer {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "HapticPlayer")

    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?

    func play(_ pattern: HapticPattern, soundPlaying: Bool = true) {
        guard supportsHaptics else { return }
        playCoreHaptics(events(for: pattern), allowRetry: true)
    }

    func stop() {}

    private func events(for pattern: HapticPattern) -> [CHHapticEvent] {
        switch pattern {
        case .start:
            return [transient(at: 0, intensity: 0.6, sharpness: 0.5)]
        case .tick:
            return [transient(at: 0, intensity: 1, sharpness: 0.85)]
        case .finish:
            // Three hard knocks followed by a buzz, noticeable even on a bench.
            return [
                transient(at: 0, intensity: 1, sharpness: 0.7),
                transient(at: 0.12, intensity: 1, sharpness: 0.7),
                transient(at: 0.24, intensity: 1, sharpness: 0.7),
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35),
                    ],
                    relativeTime: 0.4,
                    duration: 0.6
                ),
            ]
        }
    }

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }

    private func playCoreHaptics(_ events: [CHHapticEvent], allowRetry: Bool) {
        do {
            let engine = try runningEngine()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            Self.logger.debug("Core Haptics play failed (retry=\(allowRetry, privacy: .public)): \(error.localizedDescription, privacy: .public)")
            engine = nil
            // Retry once with a fresh engine so an audio interruption doesn't drop the finish cue.
            if allowRetry {
                playCoreHaptics(events, allowRetry: false)
            }
        }
    }

    private func runningEngine() throws -> CHHapticEngine {
        if let engine {
            try engine.start()
            return engine
        }
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        engine.stoppedHandler = { [weak self] _ in
            Task { @MainActor in
                self?.engine = nil
            }
        }
        engine.resetHandler = { [weak self] in
            Task { @MainActor in
                guard let self, UIApplication.shared.applicationState == .active else {
                    self?.engine = nil
                    return
                }
                do {
                    try self.engine?.start()
                } catch {
                    self.engine = nil
                }
            }
        }
        try engine.start()
        self.engine = engine
        return engine
    }
}
#endif
