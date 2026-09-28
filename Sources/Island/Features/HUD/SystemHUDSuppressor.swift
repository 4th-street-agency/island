import Foundation

/// Hides the macOS volume and brightness overlay by pausing OSDUIHelper (SIGSTOP), and guarantees it comes back.
/// The watchdog is a tiny shell that blocks on Island's pipe; when Island exits for any reason, including a crash,
/// the pipe closes and the shell resumes OSDUIHelper. Pausing it also hides the Caps Lock and keyboard backlight
/// overlays, which the same process draws.
@MainActor
final class SystemHUDSuppressor {
    static let shared = SystemHUDSuppressor()

    private(set) var isEnabled = false
    private var watchdog: Process?
    private var watchdogPipe: Pipe?

    func enable() {
        guard !isEnabled else { return }
        isEnabled = true
        startWatchdog()
        pauseHelper()
    }

    func disable() {
        guard isEnabled else { return }
        isEnabled = false
        resumeHelper()
        try? watchdogPipe?.fileHandleForWriting.close()
        watchdog = nil
        watchdogPipe = nil
    }

    /// launchd can restart OSDUIHelper; pause it again whenever Island shows a HUD.
    func reassert() {
        if isEnabled { pauseHelper() }
    }

    private func pauseHelper() {
        for pid in ProcessTree.pids(named: "OSDUIHelper") { kill(pid, SIGSTOP) }
    }

    private func resumeHelper() {
        for pid in ProcessTree.pids(named: "OSDUIHelper") { kill(pid, SIGCONT) }
    }

    private func startWatchdog() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "cat > /dev/null; /usr/bin/pkill -CONT -x OSDUIHelper"]
        let pipe = Pipe()
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }
        watchdog = process
        watchdogPipe = pipe
    }
}
