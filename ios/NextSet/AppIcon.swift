import OSLog
import UIKit

/// The icon on the Home Screen in the chosen colour.
@MainActor
enum AppIcon {
    private static let logger = Logger(subsystem: "com.mariokernich.nextset", category: "AppIcon")

    /// iOS tells the user about the new icon with an alert of its own.
    static func apply(_ style: AccentStyle) {
        let application = UIApplication.shared
        guard application.supportsAlternateIcons, application.alternateIconName != style.iconName else { return }
        application.setAlternateIconName(style.iconName) { error in
            if let error {
                logger.error("Changing the icon failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
