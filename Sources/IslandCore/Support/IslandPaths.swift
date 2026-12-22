import Foundation

/// Where Island keeps its own data. Everything lives under one folder so it is easy to find and delete.
public enum IslandPaths {
    public static func support(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/Island", isDirectory: true)
    }

    public static func agentInbox(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("agent-inbox.jsonl")
    }

    /// The Unix socket a waiting `Island --permission` connects to. macOS refuses a socket path of 104 bytes or more.
    public static func agentSocket(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("agent.sock")
    }

    public static func tray(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("Tray", isDirectory: true)
    }

    public static func clipboard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("Clipboard", isDirectory: true)
    }

    public static func claudeLimits(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("claude-limits.json")
    }

    /// Why breaks paused for a call (`CallPauseLog`), one line each.
    public static func callPauseLog(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        support(home: home).appendingPathComponent("call-pause.log")
    }
}
