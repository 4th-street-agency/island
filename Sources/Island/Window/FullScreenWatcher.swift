import AppKit
import SwiftUI
import IslandCore

/// Fades the island out while the frontmost app fills the island's screen.
@MainActor
final class FullScreenWatcher {
    private let model: AppModel
    private let screen: () -> NSScreen?
    private var observers: [NSObjectProtocol] = []
    private var recheck: DispatchWorkItem?

    init(model: AppModel, screen: @escaping () -> NSScreen?) {
        self.model = model
        self.screen = screen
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
        let hide = Prefs.bool(.hideInFullScreen) && screen().map(Self.frontmostIsFullScreen(on:)) == true
        guard model.isHiddenForFullScreen != hide else { return }
        withAnimation(IslandMotion.contentOut.animation) { model.isHiddenForFullScreen = hide }
    }

    static func frontmostIsFullScreen(on screen: NSScreen) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let size = screen.frame.size
        return windows.contains { window in
            guard (window[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return rect.size == size
        }
    }
}
