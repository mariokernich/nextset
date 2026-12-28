import SwiftUI

/// How the main screen arranges the dial and the timers.
enum HomeLayout: Equatable {
    /// One scrolling column.
    case stacked
    /// Dial and timers side by side: landscape, iPad and iPhone Duo fully open.
    case columns
    /// Half open with an upright fold: one column on each side of it.
    case leadingTrailing(fold: CGRect)
    /// Half open with a level fold: the dial above it, the controls below.
    case topBottom(fold: CGRect)

    var isBook: Bool {
        if case .leadingTrailing = self { true } else { false }
    }

    /// Smallest half that still has room for the dial or the controls.
    private static let minimumHalf: CGFloat = 200

    /// Two columns fit from here on: the closed iPhone Duo on its side leaves
    /// a little under 600 points next to its status bar.
    private static let minimumColumnsWidth: CGFloat = 540

    /// - Parameters:
    ///   - size: The space of the main screen.
    ///   - fold: The part of that space the fold takes up while the device is
    ///     half open, `nil` when there is none.
    init(size: CGSize, fold: CGRect?) {
        if let fold {
            if fold.width > fold.height,
               min(fold.minY, size.height - fold.maxY) >= Self.minimumHalf {
                self = .topBottom(fold: fold)
                return
            }
            if fold.height > fold.width,
               min(fold.minX, size.width - fold.maxX) >= Self.minimumHalf {
                self = .leadingTrailing(fold: fold)
                return
            }
        }
        self = size.width >= Self.minimumColumnsWidth && size.width > size.height ? .columns : .stacked
    }
}

extension GeometryProxy {
    /// The fold of an iPhone Duo while it is half open. The system reports no
    /// active division when the device is closed, fully open or has no fold.
    var activeFold: CGRect? {
        // Older Xcodes (the CI runs 26.6) lack this API.
        #if canImport(SwiftUI, _version: 8.2)
        guard #available(iOS 27.1, *) else { return nil }
        return reservedRegions(kind: .division).first(where: \.isActive)?.frame
        #else
        return nil
        #endif
    }
}
