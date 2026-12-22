import Darwin
import Foundation
import Testing
@testable import IslandCore

/// Real socket pairs, never a path on disk.
@Suite struct SocketSendTests {
    private func pair() throws -> (Int32, Int32) {
        var fds: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        var on: Int32 = 1
        for fd in fds {
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        }
        return (fds[0], fds[1])
    }

    @Test func aShortLineArrives() throws {
        let (a, b) = try pair()
        defer { close(a); close(b) }
        #expect(SocketSend.all("hello\n", to: a, within: 2))
        var bytes = [UInt8](repeating: 0, count: 64)
        #expect(read(b, &bytes, bytes.count) == 6)
        #expect(String(decoding: bytes[..<6], as: UTF8.self) == "hello\n")
    }

    @Test func aReaderThatNeverReadsEndsAtTheLimit() throws {
        let (a, b) = try pair()
        defer { close(a); close(b) }
        let start = Date()
        #expect(!SocketSend.all(String(repeating: "x", count: 4_000_000), to: a, within: 0.3))
        let took = Date().timeIntervalSince(start)
        #expect(took >= 0.25 && took < 2)
    }

    @Test func aClosedReaderEndsAtOnce() throws {
        let (a, b) = try pair()
        defer { close(a) }
        close(b)
        #expect(!SocketSend.all("hello\n", to: a, within: 2))
    }
}
