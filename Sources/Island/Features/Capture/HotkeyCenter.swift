import AppKit
import Carbon.HIToolbox
import IslandCore
import os

/// System-wide shortcuts through Carbon's `RegisterEventHotKey`, which needs no permission. Both Command keys together
/// (`CaptureShortcut.bothCommand`) has no key for Carbon, so it is read from modifier changes by event monitors instead;
/// outside Island those need Accessibility, as the volume and brightness keys do.
@MainActor
final class HotkeyCenter {
    var onPress: (CaptureAction) -> Void = { _ in }
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: CaptureAction] = [:]
    private var handler: EventHandlerRef?
    /// The action on both Command keys, and the monitors that watch for them while one is bound.
    private var chordAction: CaptureAction?
    private var chord = BothCommandChord()
    private var chordMonitors: [Any] = []
    /// While Settings records a shortcut, pressing both Command keys records them instead of capturing.
    static var paused = false
    private static weak var current: HotkeyCenter?
    /// 'ISLD'.
    private static let signature: OSType = 0x4953_4C44

    init() {
        Self.current = self
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotkeyCenter.current?.fire(number) } }
            return noErr
        }, 1, &type, nil, &handler)
    }

    /// Replaces every registration; returns the actions whose shortcut could not be registered.
    @discardableResult
    func register(_ bindings: [CaptureAction: CaptureShortcut]) -> Set<CaptureAction> {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        actions = [:]
        var failed = Set<CaptureAction>()
        // The first action on both Command keys takes them; a second one is "in use", as a doubled Carbon key is.
        let chordActions = CaptureAction.allCases.filter { bindings[$0]?.isBothCommand == true }
        setChord(chordActions.first)
        failed.formUnion(chordActions.dropFirst())
        for (index, action) in CaptureAction.allCases.enumerated() {
            guard let shortcut = bindings[action], !shortcut.isBothCommand else { continue }
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actions[id.id] = action
            } else {
                failed.insert(action)
            }
        }
        return failed
    }

    private var escapeRef: EventHotKeyRef?
    private var onEscape: (() -> Void)?
    /// Outside the actions' ids, which count up from 1.
    private static let escapeID: UInt32 = 0xE5C0

    /// Esc while live markup's ring is open or it is drawing, nil to let Esc go. A hotkey, so it ends drawing whichever
    /// window has the keyboard ("never leave Isaac stuck in drawing mode", 2026-12-21). `register(_:)` never touches
    /// it. False when macOS would not register it.
    @discardableResult
    func setEscape(_ handler: (() -> Void)?) -> Bool {
        onEscape = handler
        guard handler != nil else {
            if let escapeRef { UnregisterEventHotKey(escapeRef) }
            escapeRef = nil
            return true
        }
        guard escapeRef == nil else { return true }
        let id = EventHotKeyID(signature: Self.signature, id: Self.escapeID)
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &escapeRef)
        guard status == noErr, escapeRef != nil else {
            escapeRef = nil
            onEscape = nil
            Logger(subsystem: "com.4thstreet.island", category: "record")
                .error("markup.escapeFailed \(status, privacy: .public)")
            return false
        }
        return true
    }

    private func setChord(_ action: CaptureAction?) {
        chordAction = action
        if action == nil {
            for monitor in chordMonitors { NSEvent.removeMonitor(monitor) }
            chordMonitors = []
            chord = BothCommandChord()
            return
        }
        guard chordMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        // Global for the other apps, local for Island's own windows, which global monitors never see.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type, flags = event.modifierFlags.rawValue
            MainActor.assumeIsolated { self?.chordEvent(type, flags) }
        }) { chordMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type, flags = event.modifierFlags.rawValue
            MainActor.assumeIsolated { self?.chordEvent(type, flags) }
            return event
        }) { chordMonitors.append(local) }
    }

    private func chordEvent(_ type: NSEvent.EventType, _ flags: UInt) {
        if type == .keyDown {
            chord.keyDown(flags)
        } else if chord.flagsChanged(flags), let chordAction, !Self.paused {
            onPress(chordAction)
        }
    }

    private func fire(_ number: UInt32) {
        if number == Self.escapeID {
            onEscape?()
        } else if let action = actions[number] {
            onPress(action)
        }
    }
}
