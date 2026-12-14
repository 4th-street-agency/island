import Foundation

/// Where a trackpad slide's level is shown: macOS's own volume or brightness overlay, or Island's HUD.
public enum TrackpadOSDRoute: Equatable, Sendable {
    case native, island

    /// Native failures in a row after which it is not tried again until relaunch.
    public static let maxNativeFailures = 3

    /// Native only when it loaded, the system overlay is not paused (`SystemHUDSuppressor`, where it could not draw)
    /// and it has failed fewer than `maxNativeFailures` times in a row; else Island's HUD.
    public static func choose(nativeLoaded: Bool, consecutiveFailures: Int, systemOverlayPaused: Bool) -> TrackpadOSDRoute {
        guard nativeLoaded, !systemOverlayPaused, max(0, consecutiveFailures) < maxNativeFailures else { return .island }
        return .native
    }
}
