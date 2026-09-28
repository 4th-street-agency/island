import Foundation
import IslandCore

/// `Island --hook`: Claude Code pipes one hook event on stdin; append one compact line to the inbox and exit.
enum HookEntry {
    static func run() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let line = AgentHookCompactor.line(fromHookInput: input, environment: ProcessInfo.processInfo.environment,
                                                 now: Date()) else { return }
        let url = IslandPaths.agentInbox()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // O_APPEND keeps concurrent hooks from interleaving within a line.
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let bytes = Array((line + "\n").utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }
}
