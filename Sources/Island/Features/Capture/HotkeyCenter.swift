import AppKit
import Carbon.HIToolbox
import IslandCore

/// System-wide shortcuts through Carbon's `RegisterEventHotKey`, which needs no permission.
@MainActor
final class HotkeyCenter {
    var onPress: (CaptureAction) -> Void = { _ in }
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: CaptureAction] = [:]
    private var handler: EventHandlerRef?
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
        for (index, action) in CaptureAction.allCases.enumerated() {
            guard let shortcut = bindings[action] else { continue }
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

    private func fire(_ number: UInt32) {
        if let action = actions[number] { onPress(action) }
    }
}
