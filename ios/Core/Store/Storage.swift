import Foundation
import OSLog

/// Small JSON wrapper around `UserDefaults`.
struct Storage {
    enum Key: String {
        case library = "library.v1"
        case settings = "settings.v1"
        case timer = "timer.v1"
        case timerModifiedAt = "timerModifiedAt.v1"
        case sharedTimer = "sharedTimer.v1"

        var corruptBackupKey: String { "\(rawValue).corrupt" }
    }

    enum LoadResult<Value> {
        case missing
        case loaded(Value)
        case corrupted(Data)
    }

    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "Storage")

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadResult<Value: Decodable>(_ type: Value.Type, key: Key) -> LoadResult<Value> {
        guard let data = defaults.data(forKey: key.rawValue) else { return .missing }
        do {
            return .loaded(try JSONDecoder().decode(Value.self, from: data))
        } catch {
            Self.logger.error("Failed to decode \(key.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return .corrupted(data)
        }
    }

    func load<Value: Decodable>(_ type: Value.Type, key: Key) -> Value? {
        if case .loaded(let value) = loadResult(type, key: key) {
            return value
        }
        return nil
    }

    func backupCorrupted(_ data: Data, for key: Key) {
        defaults.set(data, forKey: key.corruptBackupKey)
    }

    func save<Value: Encodable>(_ value: Value, key: Key) {
        do {
            let data = try JSONEncoder().encode(value)
            defaults.set(data, forKey: key.rawValue)
        } catch {
            Self.logger.error("Failed to encode \(key.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
