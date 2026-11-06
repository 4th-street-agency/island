import AppKit
import ApplicationServices
import IslandCore
import os

/// Notices a Focus turning on or off by watching for the macOS Focus banner, the one place macOS says which Focus
/// changed (`FocusBanner`). The banner itself cannot be hidden: `MenuBarAgent` owns it and ignores every accessibility
/// request to hide, move, resize or dismiss it (measured 2026-11-06). Needs Accessibility.
@MainActor
final class FocusBannerWatcher {
    private static let agent = "MenuBarAgent.app"
    /// A banner fills in after its window appears and can change while up, so its labels are read until it goes.
    private static let readInterval: TimeInterval = 0.15
    private static let maxReads = 30

    private let log = Logger(subsystem: "com.4thstreet.island", category: "focus")
    private let onChange: (FocusChange) -> Void
    private var observer: AXObserver?
    private var agentPID: pid_t?
    private var agentCheck: Timer?
    private var lastShown: FocusChange?

    /// The system's own words for the state, from Control Center's strings.
    private lazy var stateWords: (on: String, off: String) = {
        let bundle = Bundle(path: "/System/Library/CoreServices/ControlCenter.app")
        return (bundle?.localizedString(forKey: "FOCUS_MODE_ON", value: "On", table: "Focus") ?? "On",
                bundle?.localizedString(forKey: "FOCUS_MODE_OFF", value: "Off", table: "Focus") ?? "Off")
    }()

    init(onChange: @escaping (FocusChange) -> Void) {
        self.onChange = onChange
    }

    var isRunning: Bool { agentCheck != nil }

    func start() {
        guard agentCheck == nil else { return }
        bind()
        // MenuBarAgent can restart, and an observer does not follow it to the new process.
        agentCheck = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.bind() }
        }
    }

    func stop() {
        agentCheck?.invalidate()
        agentCheck = nil
        unbind()
    }

    private func bind() {
        let pid = NSWorkspace.shared.runningApplications
            .first { $0.bundleURL?.lastPathComponent == Self.agent }?.processIdentifier
        guard let pid, pid != agentPID else { return }
        unbind()
        let callback: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<FocusBannerWatcher>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.windowCreated(element) }
        }
        var created: AXObserver?
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let status = AXObserverAddNotification(created, app, kAXWindowCreatedNotification as CFString,
                                               Unmanaged.passUnretained(self).toOpaque())
        guard status == .success else {
            log.error("could not watch MenuBarAgent: \(status.rawValue, privacy: .public)")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
        agentPID = pid
    }

    private func unbind() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        agentPID = nil
    }

    private func windowCreated(_ window: AXUIElement) {
        AXUIElementSetMessagingTimeout(window, 0.25)
        guard Self.string(window, kAXIdentifierAttribute) == FocusBanner.identifier else { return }
        lastShown = nil
        read(window, readsLeft: Self.maxReads)
    }

    private func read(_ window: AXUIElement, readsLeft: Int) {
        guard Self.string(window, kAXRoleAttribute) != nil else { return } // The banner has gone.
        var texts: [String] = []
        var symbols: [String] = []
        Self.collect(window, depth: 0, texts: &texts, symbols: &symbols)
        let change = FocusBanner.read(texts: texts, symbols: symbols, onWord: stateWords.on, offWord: stateWords.off)
        if let change, change != lastShown {
            lastShown = change
            log.notice("\(change.name, privacy: .public) on=\(change.isOn, privacy: .public)")
            onChange(change)
        } else if change == nil, readsLeft == Self.maxReads - 5 {
            log.notice("unread banner: \(texts, privacy: .public)")
        }
        guard readsLeft > 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.readInterval) { [weak self] in
            MainActor.assumeIsolated { self?.read(window, readsLeft: readsLeft - 1) }
        }
    }

    /// The banner's labels in order, and its images' symbol names (an image's identifier is its symbol).
    private static func collect(_ element: AXUIElement, depth: Int, texts: inout [String], symbols: inout [String]) {
        if string(element, kAXRoleAttribute) == kAXImageRole {
            if let id = string(element, kAXIdentifierAttribute), NSImage(systemSymbolName: id, accessibilityDescription: nil) != nil {
                symbols.append(id)
            }
        } else {
            for attribute in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                if let text = string(element, attribute), !text.isEmpty { texts.append(text) }
            }
        }
        guard depth < 8 else { return }
        var children: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let children = children as? [AXUIElement] else { return }
        for child in children.prefix(24) { collect(child, depth: depth + 1, texts: &texts, symbols: &symbols) }
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
