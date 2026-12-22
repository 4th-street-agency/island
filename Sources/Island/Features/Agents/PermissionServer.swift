import Darwin
import Foundation
import IslandCore
import os

/// The Unix socket a waiting `Island --permission` connects to (Isaac 2026-12-21: "approved, go with socket option").
/// One connection is one pending prompt: one request line up, one reply line down.
///
/// All state lives on one private serial queue. Every callback reaches main through `DispatchQueue.main.async` issued
/// from that queue, so a connection's `onRequest` always runs before its `onClose`. Each callback carries the
/// `generation` it was made in and is dropped when `stop()` or a new `start()` came first.
final class PermissionServer: @unchecked Sendable {
    private final class Connection {
        let fd: Int32
        let source: DispatchSourceRead
        var buffer = Data()
        /// Set once its request was read. Later bytes are ignored.
        var id: String?

        init(fd: Int32, source: DispatchSourceRead) {
            self.fd = fd
            self.source = source
        }
    }

    private static let maxRequestBytes = 64 * 1024
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "permission")

    private let path: String
    private let onRequest: @MainActor (PermissionWireRequest) -> Void
    private let onClose: @MainActor (String) -> Void
    private let queue = DispatchQueue(label: "com.4thstreet.island.permission-server")

    // Only touched on `queue`.
    private var listener: DispatchSourceRead?
    private var connections: [Int32: Connection] = [:]
    private var generation = 0
    /// The socket file this server made. A second Island replaces the file when it starts, and then `stop()` here must
    /// not remove the other's.
    private var fileNumber: ino_t?

    init(path: String, onRequest: @escaping @MainActor (PermissionWireRequest) -> Void,
         onClose: @escaping @MainActor (String) -> Void) {
        self.path = path
        self.onRequest = onRequest
        self.onClose = onClose
    }

    /// False when the socket could not be made. Starting a running server does nothing.
    func start() -> Bool {
        queue.sync { listener != nil || listen() }
    }

    /// Closes every waiting connection without `onClose`: each hook sees the close and exits silently, so its terminal
    /// prompt stays as it was. No callback runs after this returns, when it is called on main.
    func stop() {
        queue.sync {
            generation += 1
            for connection in connections.values { connection.source.cancel() }
            connections.removeAll()
            guard let listener else { return }
            listener.cancel()
            self.listener = nil
            if let fileNumber, fileNumber == Self.fileNumber(at: path) { unlink(path) }
            fileNumber = nil
        }
    }

    /// Answers one prompt and closes its connection, without `onClose`. An id that already closed does nothing.
    func send(_ reply: PermissionReply, to id: String) {
        queue.async { [self] in
            guard let connection = connections.values.first(where: { $0.id == id }) else { return }
            let bytes = Array("\(reply.rawValue)\n".utf8)
            // A few bytes into an empty buffer never go out in part. An error means the hook just left.
            while write(connection.fd, bytes, bytes.count) < 0 && errno == EINTR {}
            drop(connection)
        }
    }

    // MARK: On the queue

    private func listen() -> Bool {
        guard var address = sockaddr_un(path: path) else { return failed(ENAMETOOLONG) }
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return failed(errno) }
        // A file left by a crash. A hook that waited on that Island already saw its connection close.
        unlink(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if bound == 0 { fileNumber = Self.fileNumber(at: path) }
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            if bound == 0 { unlink(path) }
            return failed(code)
        }
        configure(fd)

        generation += 1
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptAll(fd) }
        source.setCancelHandler { close(fd) }
        listener = source
        source.resume()
        return true
    }

    private static func fileNumber(at path: String) -> ino_t? {
        var info = stat()
        return lstat(path, &info) == 0 ? info.st_ino : nil
    }

    private func failed(_ code: Int32) -> Bool {
        Self.log.error("permission server did not start, errno \(code, privacy: .public)")
        return false
    }

    private func acceptAll(_ listenerFD: Int32) {
        while true {
            let fd = accept(listenerFD, nil, nil)
            guard fd >= 0 else { return }
            var uid = uid_t.max
            var gid = gid_t.max
            guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
                Self.log.error("rejected a connection from another user")
                close(fd)
                continue
            }
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            configure(fd)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            let connection = Connection(fd: fd, source: source)
            connections[fd] = connection
            source.setEventHandler { [weak self, weak connection] in
                guard let self, let connection else { return }
                self.read(connection)
            }
            source.setCancelHandler { close(fd) }
            source.resume()
        }
    }

    /// One read per event (the source fires again while there is more), so no client can hold the queue.
    private func read(_ connection: Connection) {
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        let count = Darwin.read(connection.fd, &chunk, chunk.count)
        if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
        guard count > 0 else { return closed(connection) }
        guard connection.id == nil else { return }
        connection.buffer.append(contentsOf: chunk[0..<count])
        guard let newline = connection.buffer.firstIndex(of: 0x0A) else {
            if connection.buffer.count > Self.maxRequestBytes { drop(connection) }
            return
        }
        guard newline <= Self.maxRequestBytes,
              let request = PermissionWireRequest.decode(Data(connection.buffer[..<newline])),
              !connections.values.contains(where: { $0.id == request.id }) else { return drop(connection) }
        connection.id = request.id
        connection.buffer.removeAll()
        onMain { $0.onRequest(request) }
    }

    private func closed(_ connection: Connection) {
        drop(connection)
        if let id = connection.id { onMain { $0.onClose(id) } }
    }

    private func drop(_ connection: Connection) {
        connections[connection.fd] = nil
        connection.source.cancel()
    }

    private func onMain(_ body: @escaping @MainActor (PermissionServer) -> Void) {
        let made = generation
        DispatchQueue.main.async { [self] in
            guard queue.sync(execute: { listener != nil && generation == made }) else { return }
            MainActor.assumeIsolated { body(self) }
        }
    }

    /// Non blocking, and never handed to a child process, which would hold a connection open after Island closed it.
    private func configure(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }
}

extension sockaddr_un {
    /// Nil for a path of 104 UTF-8 bytes or more: `sun_path` holds 104 with its closing zero.
    init?(path: String) {
        self.init()
        guard path.utf8.count < MemoryLayout.size(ofValue: sun_path) else { return nil }
        sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &sun_path) { $0.copyBytes(from: path.utf8) }
    }
}
