import Darwin
import Foundation
import IslandCore
import os

/// `Island --permission`: Claude Code pipes one permission request on stdin. Send it to Island and wait for the answer
/// clicked or keyed there (Isaac 2026-12-21: "approved, go with socket option").
///
/// The terminal prompt is already showing while this waits (measured 2026-12-21), so waiting costs nothing. When Island
/// is not there, or goes away, this exits 0 with no output and the terminal behaves as it did before.
enum PermissionHookEntry {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "permission")

    /// `--socket <path>` is for smoke tests only. The installed command never passes it.
    static func run(arguments: [String]) {
        signal(SIGPIPE, SIG_IGN)
        let origin = Origin.now
        // Claude Code can be gone already, killed while this binary was starting. Asked again before connecting.
        guard origin.claude != nil else { return }
        guard let data = try? FileHandle.standardInput.readToEnd(),
              let input = PermissionHookInput.parse(data) else { return }
        var path = IslandPaths.agentSocket().path
        if let index = arguments.firstIndex(of: "--socket") {
            // A smoke test that lost its path must not reach the real Island.
            guard arguments.indices.contains(index + 1) else { return }
            path = arguments[index + 1]
        }

        let now = Date()
        let tail = TranscriptTail(path: input.transcriptPath)
        let wait = PermissionHookWait(start: now, input: input)
        let request = PermissionWireRequest.make(from: input, id: UUID().uuidString,
                                                 environment: ProcessInfo.processInfo.environment, now: now)
        guard Origin.now == origin, let line = request.encodedLine(), let fd = connect(to: path) else { return }
        guard send(line + "\n", to: fd) else {
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)

        let outcome = waitForOutcome(fd: fd, wait: wait, tail: tail, origin: origin)
        close(fd)
        if let output = outcome.output {
            print(output)
            fflush(stdout)
        }
        // Notice, not info: info lines are not kept, so `log show` would miss them. Never the command or a path.
        log.notice("\(input.tool, privacy: .public) \(outcome.reply?.rawValue ?? "none", privacy: .public) \(outcome.end.rawValue, privacy: .public)")
    }

    /// Who started this hook: its shell, and the Claude Code above the shell. The installed command ends in `|| true`, so
    /// the shell stays as the parent, and when Claude Code is killed only the shell's own parent changes (measured
    /// 2026-12-22 with sh, bash and zsh).
    private struct Origin: Equatable {
        var shell: pid_t
        /// Nil once launchd has taken the shell over.
        var claude: pid_t?

        static var now: Origin {
            let shell = getppid()
            return Origin(shell: shell, claude: ProcessTree.parent(of: shell))
        }
    }

    private static func waitForOutcome(fd: Int32, wait: PermissionHookWait, tail: TranscriptTail,
                                       origin: Origin) -> PermissionHookWait.Outcome {
        var buffer = Data()
        while true {
            var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, 500)
            var events: [PermissionHookWait.Event] = []
            if ready > 0 || (ready < 0 && errno != EINTR) {
                // Island writes its answer and closes at once, so the answer and the hangup can arrive together: read
                // everything first, and let a whole line win over the hangup.
                let ended = drain(fd, into: &buffer)
                if let newline = buffer.firstIndex(of: 0x0A) {
                    events.append(.reply(String(decoding: buffer[..<newline], as: UTF8.self)))
                } else if ended || ready < 0 || poller.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 {
                    events.append(.closed)
                }
            }
            if tail.sawToolResult() { events.append(.transcriptAnswered) }
            if Origin.now != origin { events.append(.parentGone) }
            events.append(.tick(Date()))
            for event in events {
                if let outcome = wait.handle(event) { return outcome }
            }
        }
    }

    /// Far past the longest answer line.
    private static let maxReplyBytes = 1024

    /// Reads up to a whole line of what is there now. True at the end of the connection, on an error, or when what
    /// came is too long to be an answer.
    private static func drain(_ fd: Int32, into buffer: inout Data) -> Bool {
        var chunk = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                if buffer.contains(0x0A) { return false }
                if buffer.count > maxReplyBytes { return true }
            } else if count == 0 {
                return true
            } else if errno != EINTR {
                return errno != EAGAIN
            }
        }
    }

    private static func connect(to path: String) -> Int32? {
        guard var address = sockaddr_un(path: path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    private static func send(_ text: String, to fd: Int32) -> Bool {
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let count = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return false }
            bytes = bytes.dropFirst(count)
        }
        return true
    }
}
