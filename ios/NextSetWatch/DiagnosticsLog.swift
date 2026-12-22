import Foundation
import Observation
import StoreKit

/// What happened around the countdown, for tests with TestFlight builds:
/// when the app was woken, in which state, and whether a tap was sent. Shown
/// in a sub-screen of the watch settings; never in App Store builds.
@MainActor
@Observable
final class DiagnosticsLog {
    static let shared = DiagnosticsLog()

    private static let key = "diagnostics.v1"
    private static let limit = 80

    #if DEBUG
    private(set) var isEnabled = true
    #else
    private(set) var isEnabled = false
    #endif

    private(set) var entries: [String]

    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private init() {
        #if DEBUG
        entries = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        #else
        entries = []
        #endif
    }

    /// Detects TestFlight (`.sandbox`) without deprecated `appStoreReceiptURL`
    /// and purges stale diagnostics data on App Store builds.
    func refreshEnvironment() {
        #if !DEBUG
        Task {
            if case .verified(let transaction) = try? await AppTransaction.shared,
               transaction.environment == .sandbox {
                self.isEnabled = true
                self.entries = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
            } else {
                self.isEnabled = false
                self.entries = []
                UserDefaults.standard.removeObject(forKey: Self.key)
            }
        }
        #endif
    }

    func add(_ text: @autoclosure () -> String) {
        guard isEnabled else { return }
        entries.append("\(formatter.string(from: .now)) \(text())")
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
        UserDefaults.standard.set(entries, forKey: Self.key)
    }

    func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}
