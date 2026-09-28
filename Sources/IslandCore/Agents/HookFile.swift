import Foundation

/// The rules both config installers share (`~/.claude/settings.json` and `~/.cursor/hooks.json`), so they
/// live in one place: how Island's tagged commands look, how a hooks file is read and rewritten, and when
/// an existing value is too unexpected to touch.
public enum HookFile {
    public enum Error: Swift.Error, Equatable {
        /// The file, or a value Island would have to change, is not in a shape Island understands.
        /// Nothing is written.
        case unreadableSettings
    }

    /// Silent and harmless if Island is ever deleted: the guard fails and `|| true` keeps the exit code 0.
    public static func command(executable: String, argument: String, marker: String) -> String {
        "[ -x '\(executable)' ] && '\(executable)' \(argument) || true \(marker)"
    }

    /// The `hooks` object, or an empty one when there is none. Throws when `hooks` exists but is not an object.
    public static func hooks(in settings: [String: Any]) throws -> [String: Any] {
        guard let value = settings["hooks"] else { return [:] }
        guard let hooks = value as? [String: Any] else { throw Error.unreadableSettings }
        return hooks
    }

    /// The entries under one event, or none when the event is absent. Throws when the event exists but is
    /// not an array of objects, rather than letting an install replace entries it could not read.
    public static func entries(in hooks: [String: Any], event: String) throws -> [[String: Any]] {
        guard let value = hooks[event] else { return [] }
        guard let entries = value as? [[String: Any]] else { throw Error.unreadableSettings }
        return entries
    }

    /// Reads, transforms, backs up (`<name>.island-backup-<suffix>`) and atomically rewrites. Refuses a file
    /// it cannot parse, and writes nothing (not even the backup) when `transform` throws.
    public static func update(at url: URL, backupSuffix: String,
                              _ transform: ([String: Any]) throws -> [String: Any]) throws {
        let fileManager = FileManager.default
        var current: [String: Any] = [:]
        var original: Data?
        if fileManager.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Error.unreadableSettings
            }
            current = object
            original = data
        }
        let output = try JSONSerialization.data(withJSONObject: transform(current),
                                                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if let original {
            try original.write(to: url.appendingPathExtension("island-backup-\(backupSuffix)"))
        } else {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try output.write(to: url, options: .atomic)
    }
}
