import SwiftUI
import IslandCore

struct CaptureSettings: View {
    let model: AppModel
    @ObservedObject var capture: CaptureFeature
    @AppStorage(PrefKey.captureFreeze.rawValue) private var freeze = false
    @AppStorage(PrefKey.captureWindowShadow.rawValue) private var shadow = true
    @AppStorage(PrefKey.captureHideDesktopIcons.rawValue) private var hideIcons = false
    @AppStorage(PrefKey.captureCopy.rawValue) private var copy = true
    @AppStorage(PrefKey.captureCardSeconds.rawValue) private var cardSeconds = 6.0
    @AppStorage(PrefKey.captureSaveFolder.rawValue) private var saveFolder = ""
    @AppStorage(PrefKey.captureRecordMicrophone.rawValue) private var recordMicrophone = true
    @AppStorage(PrefKey.captureRecordSystemAudio.rawValue) private var recordSystemAudio = true
    @AppStorage(PrefKey.captureRecordCamera.rawValue) private var recordCamera = false
    @State private var granted = CGPreflightScreenCaptureAccess()

    init(model: AppModel) {
        self.model = model
        self.capture = model.capture
    }

    var body: some View {
        SettingsPageView(page: .capture) {
            PreviewCard(height: 170, label: "The capture card", caption: "After each capture") {
                IslandStage(metrics: model.metrics, kind: .captureCard, height: 150, scale: 1, fits: .captureCard) {
                    CaptureCardBody(title: "Area", detail: "1440 × 900 · Copied", thumbnail: nil, saved: false,
                                    actions: CaptureCardActions(copy: {}, save: {}, pin: {}, open: {}, delete: {}))
                }
            }
        } content: {
            SettingsGroup(title: "Permission") {
                SettingsRow(title: "Screen Recording",
                            caption: granted ? "Allowed." : "Needed for every capture. macOS asks again about once a month.") {
                    if !granted {
                        Button("Grant") {
                            CGRequestScreenCaptureAccess()
                            capture.openPrivacy()
                        }
                    }
                }
            }
            SettingsGroup(title: "Shortcuts") {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    ShortcutRow(action: action, failed: capture.failedShortcuts.contains(action))
                }
            }
            SettingsGroup(title: "Capturing") {
                ToggleRow(title: "Freeze the screen while choosing", caption: "Menus and hover states stay put.", isOn: $freeze)
                ToggleRow(title: "Window shadow", isOn: $shadow)
                ToggleRow(title: "Hide desktop icons", isOn: $hideIcons)
            }
            SettingsGroup(title: "Screen recording") {
                ToggleRow(title: "Microphone", caption: "Your voice, from the Mac's current input.", isOn: $recordMicrophone)
                ToggleRow(title: "System audio", caption: "What the Mac plays, without Island's own sounds.",
                          isOn: $recordSystemAudio)
                ToggleRow(title: "Camera bubble", caption: "A round view of you, bottom left. Drag it anywhere.",
                          isOn: $recordCamera)
            }
            SettingsGroup(title: "After a capture") {
                ToggleRow(title: "Copy to the clipboard", isOn: $copy)
                PickerRow(title: "Show the capture card for", selection: $cardSeconds) {
                    Text("3 seconds").tag(3.0)
                    Text("6 seconds").tag(6.0)
                    Text("10 seconds").tag(10.0)
                    Text("Until I close it").tag(0.0)
                }
                SettingsRow(title: "Save to", caption: saveFolder.isEmpty ? "Same as macOS screenshots" : saveFolder) {
                    HStack {
                        if !saveFolder.isEmpty { Button("Reset") { saveFolder = "" } }
                        Button("Choose…") { chooseFolder() }
                    }
                }
            }
            if capture.hasLockedPins {
                SettingsGroup {
                    SettingsRow(title: "Pinned captures are locked") {
                        Button("Unlock") { capture.unlockPins() }
                    }
                }
            }
        }
        .onAppear { granted = CGPreflightScreenCaptureAccess() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { saveFolder = url.path }
    }
}

/// One shortcut: its keys, Record (the next key press with ⌘, ⌃ or ⌥ becomes it, or both Command keys pressed
/// together), and Off.
private struct ShortcutRow: View {
    let action: CaptureAction
    let failed: Bool
    @AppStorage private var stored: String
    @State private var recording = false
    @State private var monitor: Any?

    init(action: CaptureAction, failed: Bool) {
        self.action = action
        self.failed = failed
        _stored = AppStorage(wrappedValue: CaptureShortcut.defaultFor(action).stored,
                             PrefKey.captureShortcut(for: action).rawValue)
    }

    var body: some View {
        SettingsRow(title: action.title, caption: caption) {
            HStack(spacing: 8) {
                Text(recording ? "Press keys" : (CaptureShortcut(stored: stored)?.display ?? "Off"))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .frame(minWidth: 60)
                Button(recording ? "Cancel" : "Record") { recording ? stop() : start() }
                Button("Off") { stored = "" }.disabled(stored.isEmpty)
            }
        }
        .onDisappear(perform: stop)
    }

    /// Both Command keys are read from other apps' events, which needs Accessibility.
    private var caption: String? {
        if failed { return "In use by another app" }
        if CaptureShortcut(stored: stored)?.isBothCommand == true, !AXIsProcessTrusted() {
            return "Needs Accessibility to work in other apps"
        }
        return nil
    }

    private func start() {
        recording = true
        HotkeyCenter.paused = true
        var chord = BothCommandChord()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let flags = event.modifierFlags
            if event.type == .flagsChanged {
                if chord.flagsChanged(flags.rawValue) {
                    stored = CaptureShortcut.bothCommand.stored
                    stop()
                }
                return event
            }
            chord.keyDown(flags.rawValue)
            guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else {
                if event.keyCode == 53 { stop() }
                return nil
            }
            let modifiers = CaptureShortcut.modifiers(command: flags.contains(.command), shift: flags.contains(.shift),
                                                      option: flags.contains(.option), control: flags.contains(.control))
            stored = CaptureShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers).stored
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        HotkeyCenter.paused = false
    }
}
