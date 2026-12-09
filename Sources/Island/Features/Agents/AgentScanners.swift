import Foundation
import IslandCore

private let home = FileManager.default.homeDirectoryForCurrentUser

enum ClaudeSessionScanner {
    static let directory = home.appendingPathComponent(".claude/sessions", isDirectory: true)

    static func scan() -> [ClaudeSessionFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let file = ClaudeSessionFileParser.parse(data),
                  isAlive(file.pid) else { return nil }
            return file
        }
    }

    static func isAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}

enum CodexScanner {
    static let root = home.appendingPathComponent(".codex/sessions", isDirectory: true)

    static func recentRollouts(within age: TimeInterval, now: Date, daysBack: Int = 1) -> [URL] {
        let calendar = Calendar.current
        var result: [URL] = []
        for offset in 0...daysBack {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = root.appendingPathComponent(String(format: "%04d/%02d/%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            result += files.filter { url in
                guard url.pathExtension == "jsonl", let modified = modificationDate(url) else { return false }
                return now.timeIntervalSince(modified) < age
            }
        }
        return result.sorted { (modificationDate($0) ?? .distantPast) > (modificationDate($1) ?? .distantPast) }
    }

    static func summary(of url: URL) -> CodexSessionSummary? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 1_000_000)) ?? Data()
        let size = (try? handle.seekToEnd()) ?? 0
        let tailStart: UInt64 = size > 256_000 ? size - 256_000 : 0
        try? handle.seek(toOffset: tailStart)
        let tail = (try? handle.readToEnd()) ?? Data()
        let first = String(decoding: head, as: UTF8.self).split(separator: "\n", maxSplits: 1).prefix(1)
        var tailLines = String(decoding: tail, as: UTF8.self).split(separator: "\n")
        if tailStart > 0, !tailLines.isEmpty { tailLines.removeFirst() }
        // rollout-2026-09-15T19-01-43-<uuid>.jsonl: the last 36 characters are the session id.
        let stem = url.deletingPathExtension().lastPathComponent
        let fallback = stem.count >= 36 ? String(stem.suffix(36)) : stem
        return CodexRolloutParser.summarize(Array(first) + tailLines, fallbackID: fallback)
    }

    /// Newest known limits, looking back up to 30 days.
    static func latestLimits(now: Date) -> CodexRateLimits? {
        for url in recentRollouts(within: 30 * 86_400, now: now, daysBack: 30).prefix(12) {
            if let limits = summary(of: url)?.limits { return limits }
        }
        return nil
    }

    private static func modificationDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}

/// Today's Claude Code token count, read incrementally from transcripts on a background queue.
final class ClaudeUsageTracker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.4thstreet.island.usage", qos: .utility)
    private let projects = home.appendingPathComponent(".claude/projects", isDirectory: true)
    private var offsets: [String: UInt64] = [:]
    private var seen = Set<String>()
    private var dayStart = Date.distantPast
    private var tally = TokenTally()
    private let formatter = ClaudeUsageLedger.transcriptFormatter()
    private static let chunkSize = 1 << 20

    func refresh(now: Date, completion: @escaping @Sendable (TokenTally) -> Void) {
        queue.async { [self] in
            let start = Calendar.current.startOfDay(for: now)
            if start != dayStart {
                dayStart = start
                offsets = [:]
                seen = []
                tally = TokenTally()
            }
            let day = DateInterval(start: start, duration: 86_400)
            let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
            for folder in folders {
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                for file in files where file.pathExtension == "jsonl" {
                    guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                          modified >= start else { continue }
                    tally.add(readNew(file, day: day))
                }
            }
            let result = tally
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Reads what was appended to a transcript since the last scan, 1 MB at a time: a day's transcripts reach hundreds
    /// of megabytes, and reading them whole made the launch peak several times the steady footprint. Lines cut by a
    /// chunk boundary carry over; an unfinished last line is read again next time.
    private func readNew(_ url: URL, day: DateInterval) -> TokenTally {
        autoreleasepool {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return TokenTally() }
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            var offset = offsets[url.path] ?? 0
            if size < offset { offset = 0 }
            guard size > offset, (try? handle.seek(toOffset: offset)) != nil else { return TokenTally() }
            var stream = ClaudeUsageStream(day: day, formatter: formatter)
            while true {
                let more: Bool = autoreleasepool {
                    guard let chunk = try? handle.read(upToCount: Self.chunkSize), !chunk.isEmpty else { return false }
                    stream.feed(chunk, seen: &seen)
                    return true
                }
                if !more { break }
            }
            offsets[url.path] = offset + stream.consumed
            return stream.tally
        }
    }
}

/// Antigravity's account quota from `agy usage --json` (2026-12-09). It asks Google's servers, so it runs off the
/// main thread and only as often as `AntigravityRefresh` allows. `--log-file /dev/null` keeps each run from leaving a
/// log file in ~/.gemini/antigravity-cli/log (measured: without it every run adds one).
enum AntigravityUsageReader {
    static let root = home.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
    private static let candidates = [
        home.appendingPathComponent(".local/bin/agy").path, "/opt/homebrew/bin/agy", "/usr/local/bin/agy",
    ]

    static func executable() -> URL? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// When Antigravity last wrote a conversation: its summaries database (and write-ahead log) and the recent
    /// conversations cache change with every turn.
    static func lastActivity() -> Date? {
        ["conversation_summaries.db", "conversation_summaries.db-wal", "cache/last_conversations.json"]
            .compactMap { path in
                try? root.appendingPathComponent(path).resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate
            }
            .max()
    }

    /// Blocks for as long as the CLI takes (about 2.5 s; stopped after 30 s). Call off the main thread.
    static func fetch(now: Date) -> AntigravityQuota? {
        guard let executable = executable() else { return nil }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--log-file", "/dev/null", "usage", "--json"]
        process.currentDirectoryURL = home
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30, execute: deadline)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return AntigravityUsageParser.parse(data, now: now)
    }
}

/// Grok Bot's weekly plan usage as the app last cached it (2026-12-09). Reads two small files; never signs in or
/// calls Grok's servers.
enum GrokBotUsageReader {
    static let folder = home.appendingPathComponent(
        "Library/Application Support/Grok Bot/sand-client-persistence", isDirectory: true)

    static func read() -> GrokBotUsage? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var files: [String: String] = [:]
        for name in names {
            if let key = GrokBotStore.key(fromFileName: name) { files[key] = name }
        }
        let slot = files[GrokBotStore.accountSlotKey]
            .flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }
            .flatMap(GrokBotStore.activeAccount(from:))
        guard let key = GrokBotStore.usageKey(among: Array(files.keys), activeAccount: slot), let name = files[key],
              let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return GrokBotUsageParser.parse(data)
    }
}
