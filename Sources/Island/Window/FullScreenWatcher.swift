import AppKit
import SwiftUI
import IslandCore

/// Fades an island out while the frontmost app fills that island's screen, each display on its own (all displays,
/// 2026-11-02), and tells the model whether it fills any screen (screen breaks pause for that).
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
        // On the notched display a full screen window sits below the notch (`FullScreenMatch`).
        func filled(_ screen: NSScreen) -> Bool {
            sizes.contains { FullScreenMatch.fills(window: $0, screen: screen.frame.size, topInset: screen.safeAreaInsets.top) }
        }
        // Screen breaks pause for a full screen app on any display, whatever the hide setting.
        model.frontmostIsFullScreen = NSScreen.screens.contains(where: filled)
        let hide = Prefs.bool(.hideInFullScreen) ? Set(screens().filter(filled).map(\.displayID)) : []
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
