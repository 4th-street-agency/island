import AppKit
import AVFoundation
import IslandCore
import os

/// The face bubble on screen recordings (2026-10-26 spec): a round, mirrored camera preview in a floating window the
/// recording picks up, the way Loom does. Draggable; it stays where it was left for next time.
@MainActor
final class CameraBubble {
    /// Called when the camera cannot be used (no permission, no camera): the recording goes on without the bubble.
    var onUnavailable: (String) -> Void = { _ in }
    /// The bubble is on screen (so a running recording can take it in).
    var onShown: () -> Void = {}
    /// False once `hide()` ran, so a permission answered after a cancel never opens the camera (final review I3).
    private var wanted = false

    private var panel: NSPanel?
    private var session: AVCaptureSession?
    private var moveObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.4thstreet.island", category: "record")

    var isShowing: Bool { panel != nil }

    /// `area` is what is being recorded, in AppKit screen coordinates.
    func show(in area: CGRect) {
        guard panel == nil else { return }
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            present(in: area)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard self.wanted else { return }
                        if granted { self.present(in: area) } else { self.onUnavailable("Camera not allowed") }
                    }
                }
            }
        default:
            onUnavailable("Camera not allowed")
        }
    }

    func hide() {
        wanted = false
        session?.stopRunning()
        session = nil
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func present(in area: CGRect) {
        guard wanted, panel == nil else { return }
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else {
            onUnavailable("No camera found")
            return
        }
        let session = AVCaptureSession()
        session.sessionPreset = .high
        guard session.canAddInput(input) else {
            onUnavailable("Camera is busy")
            return
        }
        session.addInput(input)
        let size = BubblePlacement.diameter
        let origin = BubblePlacement.origin(saved: Prefs.string(.captureBubbleOrigin), area: area)
        let panel = NSPanel(contentRect: NSRect(origin: origin, size: NSSize(width: size, height: size)),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.identifier = ScreenRecorder.includedWindowIdentifier
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        let view = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        view.layer?.cornerRadius = size / 2
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 3
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.bounds
        preview.videoGravity = .resizeAspectFill
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer?.addSublayer(preview)
        panel.contentView = view
        panel.orderFrontRegardless()
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel,
                                                              queue: .main) { [weak panel] _ in
            MainActor.assumeIsolated {
                if let origin = panel?.frame.origin { Prefs.set(BubblePlacement.stored(origin), .captureBubbleOrigin) }
            }
        }
        self.panel = panel
        self.session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        onShown()
        log.info("record.bubble shown at \(Int(origin.x), privacy: .public),\(Int(origin.y), privacy: .public)")
    }
}
