import Foundation

/// Owns the long-lived objects of the iPhone app.
///
/// A singleton because App Intents (Siri, Shortcuts, Action Button, Live Activity)
/// need to reach the same timer as the UI.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let store: TimerStore
    let services: PhoneServices
    private let sync: WatchSync

    private init() {
        store = TimerStore()
        services = PhoneServices()
        sync = WatchSync()
        store.sideEffects = services
        sync.alertEndDidChangeRemotely = { [services] end in
            services.watchAlertEnd = end
        }
        LiveActivityActionRouter.handle = { [store] action in
            switch action {
            case .togglePause:
                store.primaryAction()
            case .addFifteen:
                store.adjust(by: TimerStore.adjustStep)
            case .endRest:
                store.stop()
            }
        }
        sync.start(with: store)
    }
}
