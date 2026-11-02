import Foundation

public enum ScreenshotFiles {
    /// `value` is `defaults read com.apple.screencapture location`; macOS defaults to the Desktop.
    public static func directory(fromDefaultsValue value: String?, home: URL) -> URL {
        guard let value, !value.isEmpty else { return home.appendingPathComponent("Desktop", isDirectory: true) }
        let expanded = value.hasPrefix("~") ? home.path + String(value.dropFirst()) : value
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    private static let prefixes = ["Screenshot ", "Screen Shot ", "Screen Recording ", "CleanShot "]
    private static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "mov"]
    static let movieExtensions: Set<String> = ["mov", "mp4", "m4v"]

    /// macOS writes a hidden temporary file first and renames it; only the final name counts.
    public static func isScreenshot(filename: String) -> Bool {
        guard !filename.hasPrefix(".") else { return false }
        guard extensions.contains((filename as NSString).pathExtension.lowercased()) else { return false }
        return prefixes.contains { filename.hasPrefix($0) }
    }

    /// What the tray keeps a screenshot as: recordings are files (no Edit, no stacks), the rest images.
    public static func kind(of filename: String) -> TrayItem.Kind {
        isMovie(filename) ? .file : .image
    }

    static func isMovie(_ filename: String) -> Bool {
        movieExtensions.contains((filename as NSString).pathExtension.lowercased())
    }
}
