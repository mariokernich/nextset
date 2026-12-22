import Foundation
import OSLog
import UserNotifications
#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#endif

/// Schedules the "rest is over" notification for when the app is not in the
/// foreground. While the app is visible it plays the end of a rest itself.
@MainActor
final class RestNotifications: NSObject {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "RestNotifications")
    private nonisolated static let identifier = "rest-finished"
    /// Versioned filename suffix so future `ToneSynth` changes refresh cached WAVs.
    private nonisolated static let soundVersion = "v1"
    private let center = UNUserNotificationCenter.current()
    /// Guards against a slow authorization check re-adding a cancelled request.
    private var generation = 0
    /// In-memory cache of WAV filenames already written to `Library/Sounds`.
    private var preparedSounds = Set<String>()
    /// How long after the end of the rest the notification is due. With a
    /// delay it is only a fallback: an app that plays the end itself cancels
    /// it while it is still pending.
    var delay: TimeInterval = 0
    /// Diagnostics: scheduling, cancelling and presenting, e.g. "notification due +4.0s".
    var eventDidHappen: (@MainActor (String) -> Void)?

    func activate() {
        center.delegate = self
    }

    /// `handledElsewhere`: the other device announces this rest itself, e.g.
    /// the watch on the wrist. Otherwise a locked iPhone would forward its own
    /// notification to the watch as a second one.
    func update(for state: RestTimerState, settings: FeedbackSettings, handledElsewhere: Bool = false) {
        switch state.phase {
        case .running:
            if settings.notificationsEnabled, !handledElsewhere, let end = state.endDate {
                schedule(at: end, settings: settings)
            } else {
                cancel()
            }
        case .paused:
            cancel()
        case .idle:
            // The rest was ended or reset: a "rest is over" is out of date.
            cancel()
            clearDelivered()
        case .finished:
            // Leave a pending or delivered notification alone: it may be the
            // only signal the user gets while the app is in the background.
            break
        }
    }

    func cancel() {
        generation += 1
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    func clearDelivered() {
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    private func schedule(at date: Date, settings: FeedbackSettings) {
        generation += 1
        let current = generation

        Task {
            guard await checkOrRequestAuthorization() else {
                eventDidHappen?("notification not allowed")
                return
            }
            guard current == generation else { return }

            let sound = await prepareSound(for: settings)
            guard current == generation else { return }

            let interval = date.addingTimeInterval(delay).timeIntervalSinceNow
            guard interval > 0.5 else { return }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "Rest is over")
            content.body = String(localized: "Time for your next set.")
            content.interruptionLevel = .timeSensitive
            content.sound = sound

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
                eventDidHappen?(String(format: "notification due in %.0fs", interval))
            } catch {
                Self.logger.error("Failed to schedule notification: \(error.localizedDescription, privacy: .public)")
                eventDidHappen?("notification failed: \(error.localizedDescription)")
            }
        }
    }

    /// Only triggers the system permission prompt when the app is in the foreground.
    private func checkOrRequestAuthorization() async -> Bool {
        #if os(iOS)
        let isForeground = UIApplication.shared.applicationState == .active
        #else
        let isForeground = WKApplication.shared().applicationState == .active
        #endif
        return isForeground ? await Self.requestPermission() : await Self.isAuthorized()
    }

    /// Asks for permission if that hasn't happened yet, e.g. when the user
    /// turns the notification on. Returns whether notifications may be shown.
    @discardableResult
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                logger.error("Notification authorization request failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        default:
            return false
        }
    }

    /// Whether notifications may be shown, without asking for permission.
    static func isAuthorized() async -> Bool {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional:
            true
        default:
            false
        }
    }

    /// Whether notifications are turned off for the app in Settings.
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    private func prepareSound(for settings: FeedbackSettings) async -> UNNotificationSound? {
        #if os(iOS)
        // Notification sounds must be files, so the synthesised tone is written
        // to Library/Sounds once. With sounds off, a silent file still vibrates.
        guard settings.soundEnabled || settings.hapticsEnabled else { return nil }
        let name = settings.soundEnabled
            ? "nextset-\(Self.soundVersion)-\(settings.soundStyle.rawValue).wav"
            : "nextset-\(Self.soundVersion)-silent.wav"

        if preparedSounds.contains(name) {
            return UNNotificationSound(named: UNNotificationSoundName(name))
        }

        let soundEnabled = settings.soundEnabled
        let style = settings.soundStyle
        let succeeded = await Task.detached(priority: .utility) {
            Self.ensureSoundFile(named: name, soundEnabled: soundEnabled, style: style)
        }.value

        if succeeded {
            preparedSounds.insert(name)
            return UNNotificationSound(named: UNNotificationSoundName(name))
        }
        return .default
        #else
        return settings.soundEnabled || settings.hapticsEnabled ? .default : nil
        #endif
    }

    #if os(iOS)
    /// Writes the notification WAV atomically if missing or truncated (< 44-byte WAV header).
    nonisolated static func ensureSoundFile(
        named name: String,
        soundEnabled: Bool,
        style: SoundStyle,
        in folder: URL? = nil
    ) -> Bool {
        let fileManager = FileManager.default
        let targetFolder: URL
        if let folder {
            targetFolder = folder
        } else {
            guard let library = fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first else {
                return false
            }
            targetFolder = library.appendingPathComponent("Sounds", isDirectory: true)
        }
        let file = targetFolder.appendingPathComponent(name)
        if let attrs = try? fileManager.attributesOfItem(atPath: file.path),
           let size = attrs[.size] as? Int,
           size >= 44 {
            return true
        }
        let data = soundEnabled
            ? ToneSynth.wav(.finish, style: style)
            : ToneSynth.encodeWAV(ToneSynth.silence(0.4))
        do {
            try fileManager.createDirectory(at: targetFolder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            logger.error("Failed to write notification sound \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
    #endif
}

extension RestNotifications: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        guard notification.request.identifier == Self.identifier else { return [.banner, .sound] }
        #if os(watchOS)
        // An app that played the end itself has cancelled the notification
        // during its delay; one that arrives anyway is the only alert.
        await MainActor.run {
            let state = WKApplication.shared().applicationState == .active ? "active" : "not active"
            self.eventDidHappen?("notification presented, app \(state)")
        }
        return [.banner, .list, .sound]
        #else
        // In the foreground the app already shows, plays and vibrates the end.
        return []
        #endif
    }
}
