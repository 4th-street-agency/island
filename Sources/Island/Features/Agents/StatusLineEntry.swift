import Foundation
import IslandCore

/// `Island --statusline`: Claude Code pipes its status JSON on stdin. Record the plan limits for the island
/// and print a short line for Claude Code's status bar. Must stay fast; Claude Code runs it often.
enum StatusLineEntry {
    static func run() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let limits = ClaudeStatusLine.limits(fromStatusLineInput: input, now: Date())
        if let limits, let data = try? JSONEncoder().encode(limits) {
            let url = IslandPaths.claudeLimits()
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        print(ClaudeStatusLine.text(for: limits, model: ClaudeStatusLine.model(fromStatusLineInput: input)))
    }
}
