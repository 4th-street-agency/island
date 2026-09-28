import Foundation
import IslandCore

/// `Island --hook`: Claude Code pipes one hook event on stdin; append one compact line to the inbox and exit.
enum HookEntry {
    static func run() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let line = AgentHookCompactor.line(fromHookInput: input, environment: ProcessInfo.processInfo.environment,
                                                 now: Date()) else { return }
        append(line)
    }

    /// Appends one compact inbox line. Shared by every hook entry point (Claude Code, Cursor) so the
    /// O_APPEND write, which keeps concurrent hooks from interleaving within a line, lives in one place.
    static func append(_ line: String) {
        let url = IslandPaths.agentInbox()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let bytes = Array((line + "\n").utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }
}
