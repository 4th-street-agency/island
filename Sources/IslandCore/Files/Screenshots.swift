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

    /// macOS writes a hidden temporary file first and renames it; only the final name counts.
    public static func isScreenshot(filename: String) -> Bool {
        guard !filename.hasPrefix(".") else { return false }
        guard extensions.contains((filename as NSString).pathExtension.lowercased()) else { return false }
        return prefixes.contains { filename.hasPrefix($0) }
    }
}
