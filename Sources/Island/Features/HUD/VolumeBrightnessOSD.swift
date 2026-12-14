import Foundation
import IslandCore
import OSLog

/// Something that shows a volume or brightness level Island set itself.
@MainActor
protocol VolumeBrightnessOSD: AnyObject {
    /// Shows the level; true when it was shown.
    func show(_ change: MediaKeyTap.Change) -> Bool
}

/// Island's own HUD (`HUDFeature.showIslandChange`), the fallback. Always shows.
@MainActor
final class IslandHUDOSD: VolumeBrightnessOSD {
    private let hud: HUDFeature

    init(hud: HUDFeature) {
        self.hud = hud
    }

    func show(_ change: MediaKeyTap.Change) -> Bool {
        hud.showIslandChange(change)
        return true
    }
}

/// Shows a trackpad slide's or the Mute corner's level: macOS's own overlay when `TrackpadOSDRoute` picks it, else
/// Island's HUD. A native update that fails falls back to Island's HUD for that update; after
/// `TrackpadOSDRoute.maxNativeFailures` in a row native is not tried again until relaunch. Every level shown natively
/// is also noted with `HUDFeature.noteIslandChange`, so the CoreAudio listener and the brightness poll do not show it a
/// second time. Main thread only. It does not throttle: the caller offers at most 30 updates a second
/// (`TrackpadOSDThrottle`).
@MainActor
final class OSDPresenter {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "osd")

    private let hud: HUDFeature
    private let native: VolumeBrightnessOSD?
    private let island: IslandHUDOSD
    private var consecutiveFailures = 0
    private var loggedGiveUp = false

    /// With macOS's own overlay when OSD.framework loads (`NativeVolumeBrightnessOSD.make()`).
    convenience init(hud: HUDFeature) {
        self.init(hud: hud, native: NativeVolumeBrightnessOSD.make())
    }

    init(hud: HUDFeature, native: VolumeBrightnessOSD?) {
        self.hud = hud
        self.native = native
        island = IslandHUDOSD(hud: hud)
        if native == nil {
            Self.log.notice("The native volume and brightness overlay is unavailable; trackpad levels show in Island's HUD")
        }
    }

    func show(_ change: MediaKeyTap.Change) {
        let route = TrackpadOSDRoute.choose(nativeLoaded: native != nil, consecutiveFailures: consecutiveFailures,
                                            systemOverlayPaused: SystemHUDSuppressor.shared.isEnabled)
        if route == .native, let native {
            if native.show(change) {
                consecutiveFailures = 0
                hud.noteIslandChange(change)
                return
            }
            consecutiveFailures += 1
            if consecutiveFailures >= TrackpadOSDRoute.maxNativeFailures, !loggedGiveUp {
                loggedGiveUp = true
                Self.log.notice("The native overlay failed \(self.consecutiveFailures) times in a row; Island's HUD shows trackpad levels until relaunch")
            }
        }
        _ = island.show(change)
    }
}
