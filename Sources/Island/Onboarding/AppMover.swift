import AppKit
import IslandCore

/// Moves a quarantined copy of Island (opened from Downloads or straight off the disk image) into Applications, the
/// way LetsMove does: copy, drop the quarantine flag on the copy (this copy is already approved, it is running),
/// put the Downloads original in the Trash, then open the copy once this one has quit.
enum AppMover {
    enum MoveError: Error { case copyFailed }

    static func moveToApplications(from source: URL, location: InstallLocation) throws -> URL {
        let destination = URL(fileURLWithPath: "/Applications/Island.app")
        let files = FileManager.default
        // A translocated copy runs from a random read-only path; the original is where the tester put it.
        let original = location == .translocated ? originalURL(ofTranslocated: source) ?? source : source
        guard original.standardizedFileURL != destination.standardizedFileURL else { return destination }
        do {
            if files.fileExists(atPath: destination.path) {
                // An older Island goes to the Trash, never deleted outright.
                try files.trashItem(at: destination, resultingItemURL: nil)
            }
            try files.copyItem(at: source, to: destination)
        } catch {
            NSLog("Island could not move itself to Applications: \(error.localizedDescription)")
            throw MoveError.copyFailed
        }
        run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", destination.path])
        let downloads = files.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path + "/"
        if original.path.hasPrefix(downloads) {
            try? files.trashItem(at: original, resultingItemURL: nil)
        }
        return destination
    }

    /// Opens the moved copy once this process has exited, then quits.
    static func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        run("/bin/sh", ["-c", "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"", app.path],
            wait: false)
        NSApp.terminate(nil)
    }

    /// Security's SecTranslocateCreateOriginalPathForURL, looked up at run time as LetsMove does (it has no header).
    private static func originalURL(ofTranslocated url: URL) -> URL? {
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        let function = unsafeBitCast(symbol, to: Original.self)
        return function(url as CFURL, nil)?.takeRetainedValue() as URL?
    }

    private static func run(_ path: String, _ arguments: [String], wait: Bool = true) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            if wait { process.waitUntilExit() }
        } catch {
            NSLog("Island could not run \(path): \(error.localizedDescription)")
        }
    }
}
