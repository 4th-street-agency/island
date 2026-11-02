import Foundation

public enum DownloadKind: String, Equatable, Sendable {
    case safari, chromium, firefox
}

public enum DownloadClassifier {
    private static let suffixes: [(String, DownloadKind)] = [(".download", .safari), (".crdownload", .chromium), (".part", .firefox)]

    public static func kind(of filename: String) -> DownloadKind? {
        guard !filename.hasPrefix(".") else { return nil }
        return suffixes.first { filename.hasSuffix($0.0) }?.1
    }

    public static func displayName(of filename: String) -> String {
        for (suffix, _) in suffixes where filename.hasSuffix(suffix) {
            let base = String(filename.dropLast(suffix.count))
            return base.hasPrefix("Unconfirmed ") ? "Download" : base
        }
        return filename
    }

    /// The finished file's name for an in-progress one; nil when it is not a download or the name gives no clue
    /// (Chrome's "Unconfirmed 123.crdownload").
    public static func finalName(of filename: String) -> String? {
        guard kind(of: filename) != nil else { return nil }
        let name = displayName(of: filename)
        return filename.hasPrefix("Unconfirmed ") || name.isEmpty ? nil : name
    }

    /// A download that finished rather than one that was cancelled or failed: the file is there under its final
    /// name and has bytes in it.
    public static func isCompleted(name: String, size: Int64?) -> Bool {
        guard let size, size > 0 else { return false }
        return !suffixes.contains { name.hasSuffix($0.0) }
    }
}

public enum SafariDownloadInfo {
    /// Reads the Info.plist inside a Safari `.download` bundle.
    public static func progress(fromInfoPlist data: Data) -> (received: Int64, total: Int64?)? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let received = (plist["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value else { return nil }
        let total = (plist["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
        return (received, (total ?? 0) > 0 ? total : nil)
    }
}

public struct DownloadProgress: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var received: Int64
    public var total: Int64?
    public var bytesPerSecond: Double

    public var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }
}

/// Turns repeated byte counts into smoothed speeds (exponential moving average, 30% new sample).
public struct DownloadProgressTracker: Sendable {
    private struct Sample: Sendable {
        var bytes: Int64
        var at: Date
        var rate: Double
    }

    private var samples: [String: Sample] = [:]

    public init() {}

    public mutating func update(id: String, name: String, received: Int64, total: Int64?, at now: Date) -> DownloadProgress {
        var rate = 0.0
        if let previous = samples[id] {
            let elapsed = now.timeIntervalSince(previous.at)
            if elapsed > 0 {
                let instant = Double(max(0, received - previous.bytes)) / elapsed
                rate = previous.rate == 0 ? instant : previous.rate * 0.7 + instant * 0.3
            } else {
                rate = previous.rate
            }
        }
        samples[id] = Sample(bytes: received, at: now, rate: rate)
        return DownloadProgress(id: id, name: name, received: received, total: total, bytesPerSecond: rate)
    }

    public mutating func forget(id: String) {
        samples[id] = nil
    }
}

public enum ByteText {
    public static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        size(Int64(bytesPerSecond)) + "/s"
    }
}
