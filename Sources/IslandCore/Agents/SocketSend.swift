import Darwin
import Foundation

/// Writes to a non blocking socket with a limit on the whole wait, so an Island that accepted a hook's connection and
/// then stopped reading never holds the hook (audit of 2026-12-22).
public enum SocketSend {
    /// True when all of `text` was written within `limit` seconds.
    public static func all(_ text: String, to fd: Int32, within limit: TimeInterval) -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + limit
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let count = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                bytes = bytes.dropFirst(count)
                continue
            }
            guard count < 0, errno == EAGAIN || errno == EINTR else { return false }
            let left = end - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { return false }
            var poller = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            _ = poll(&poller, 1, Int32((left * 1000).rounded(.up)))
        }
        return true
    }
}
