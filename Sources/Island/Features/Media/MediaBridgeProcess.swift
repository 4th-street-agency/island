import Foundation
import IslandCore

/// Runs the bridge under /usr/bin/perl, parses its JSON lines, and restarts it if it dies.
@MainActor
final class MediaBridgeProcess {
    static let perlScript = #"use strict; use DynaLoader; my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error(); my $sym = DynaLoader::dl_find_symbol($lib, "IslandMediaStream") or die DynaLoader::dl_error(); DynaLoader::dl_install_xsub("main::stream", $sym)->();"#

    private let onMessage: (NowPlayingMessage) -> Void
    private var process: Process?
    private var input: Pipe?
    private var buffer = Data()
    private var restarts: [Date] = []
    private var stopped = false

    init(onMessage: @escaping (NowPlayingMessage) -> Void) {
        self.onMessage = onMessage
    }

    static func dylibURL() -> URL? {
        let candidates = [
            Bundle.main.privateFrameworksURL?.appendingPathComponent("libIslandMediaBridge.dylib"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("libIslandMediaBridge.dylib"),
        ].compactMap { $0 }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func start() {
        stopped = false
        guard process == nil, let library = Self.dylibURL() else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", Self.perlScript, library.path]
        let output = Pipe()
        let input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.consume(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleExit() } }
        }
        do { try process.run() } catch { return }
        self.process = process
        self.input = input
    }

    func stop() {
        stopped = true
        try? input?.fileHandleForWriting.close()
        process?.terminate()
        process = nil
        input = nil
    }

    /// False when no bridge process is running to take the command, or the write failed.
    @discardableResult
    func send(_ command: MediaCommand) -> Bool {
        guard let handle = input?.fileHandleForWriting else { return false }
        return (try? handle.write(contentsOf: Data((command.wireLine + "\n").utf8))) != nil
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...newline)
            if let message = NowPlayingDecoder.decode(line) { onMessage(message) }
        }
    }

    private func handleExit() {
        process = nil
        input = nil
        buffer.removeAll()
        guard !stopped else { return }
        let now = Date()
        restarts = restarts.filter { now.timeIntervalSince($0) < 60 } + [now]
        guard restarts.count <= 5 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }
}
