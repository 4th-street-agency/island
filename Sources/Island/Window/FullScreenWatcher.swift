import AppKit
import SwiftUI
import IslandCore

/// Fades an island out while its display shows a full screen app, each display on its own (all displays,
/// 2026-11-02), and tells the model whether any display does (screen breaks pause for that). The display's current
/// Space decides (`FullScreenMatch.isFullScreen`); the frontmost app's window size only when the Space is unknown.
@MainActor
final class FullScreenWatcher {
    private let model: AppModel
    /// The screens that have an island.
    private let screens: () -> [NSScreen]
    private var observers: [NSObjectProtocol] = []
    private var recheck: DispatchWorkItem?

    init(model: AppModel, screens: @escaping () -> [NSScreen]) {
        self.model = model
        self.screens = screens
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkNowAndAfterTheTransition() }
            })
        }
        check()
    }

    /// A Space switch can land before the full screen window reaches its final size, so check again once
    /// the transition has had time to finish.
    private func checkNowAndAfterTheTransition() {
        check()
        recheck?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.check() } }
        recheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func check() {
        let sizes = Self.frontmostWindowSizes()
        let spaces = DisplaySpaces.current()
        let shared = spaces[FullScreenMatch.sharedSpacesIdentifier]
        func filled(_ screen: NSScreen, byFrontmost: Bool = false) -> Bool {
            // On the notched display a full screen window sits below the notch (`FullScreenMatch`).
            let fills = sizes.contains {
                FullScreenMatch.fills(window: $0, screen: screen.frame.size, topInset: screen.safeAreaInsets.top)
            }
            let own = DisplaySpaces.uuid(of: screen.displayID).flatMap { spaces[$0] }
            let sharedSpaces = own == nil && shared != nil
            return byFrontmost
                ? FullScreenMatch.frontmostIsFullScreen(spaceIsFullScreen: own ?? shared, sharedSpaces: sharedSpaces,
                                                        windowFills: fills)
                : FullScreenMatch.isFullScreen(spaceIsFullScreen: own ?? shared, sharedSpaces: sharedSpaces,
                                               windowFills: fills)
        }
        // Screen breaks pause while the app in front is full screen on any display, whatever the hide setting.
        model.frontmostIsFullScreen = NSScreen.screens.contains { filled($0, byFrontmost: true) }
        let hide = Prefs.bool(.hideInFullScreen) ? Set(screens().filter { filled($0) }.map(\.displayID)) : []
        guard model.hiddenForFullScreen != hide else { return }
        withAnimation(IslandMotion.contentOut.animation) { model.hiddenForFullScreen = hide }
    }

    /// The sizes of the frontmost app's normal (layer 0) windows on screen. A window as large as a screen means
    /// the app is full screen there.
    private static func frontmostWindowSizes() -> [CGSize] {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        return windows.compactMap { window in
            guard (window[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return rect.size
        }
    }
}

/// Each display's current Space from the window server (`CGSCopyManagedDisplaySpaces`, private, looked up at run time so
/// a macOS without it falls back to the window size rather than failing to launch).
private enum DisplaySpaces {
    private typealias ConnectionID = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let functions: (ConnectionID, CopySpaces)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(handle, "CGSMainConnectionID"),
              let copy = dlsym(handle, "CGSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(connection, to: ConnectionID.self), unsafeBitCast(copy, to: CopySpaces.self))
    }()

    /// Whether each display's current Space is a full screen app's, keyed as `FullScreenMatch.currentSpaces` says.
    /// Empty when the call is missing.
    static func current() -> [String: Bool] {
        guard let (connection, copy) = functions,
              let displays = copy(connection())?.takeRetainedValue() as? [[String: Any]] else { return [:] }
        return FullScreenMatch.currentSpaces(displays)
    }

    static func uuid(of displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        return text.uppercased()
    }
}
