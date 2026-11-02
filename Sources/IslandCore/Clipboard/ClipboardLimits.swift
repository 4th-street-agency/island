import Foundation

/// How copied images are kept: an image whose PNG is over `maxBytes` is stored scaled down so its longest side is
/// `maxSide`, rather than skipped.
public enum ClipboardImages {
    public static let maxBytes = 12_000_000
    public static let maxSide = 2560

    public static func needsScaling(byteCount: Int) -> Bool {
        byteCount > maxBytes
    }

    /// The size to scale a `width` x `height` image to so its longest side is `maxSide`; nil when it already fits.
    public static func scaledSize(width: Int, height: Int) -> (width: Int, height: Int)? {
        let longest = max(width, height)
        guard longest > maxSide, width > 0, height > 0 else { return nil }
        let scale = Double(maxSide) / Double(longest)
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }
}

/// A small cache that keeps the `limit` most recently used values (for decoded clipboard images).
public struct RecentCache<Key: Hashable, Value> {
    public let limit: Int
    private var values: [Key: Value] = [:]
    /// Least recently used first.
    private var order: [Key] = []

    public init(limit: Int) {
        self.limit = max(1, limit)
    }

    public var count: Int { values.count }

    public subscript(key: Key) -> Value? {
        mutating get {
            guard let value = values[key] else { return nil }
            touch(key)
            return value
        }
        set {
            guard let newValue else {
                values[key] = nil
                order.removeAll { $0 == key }
                return
            }
            values[key] = newValue
            touch(key)
            while order.count > limit { values[order.removeFirst()] = nil }
        }
    }

    public mutating func removeAll() {
        values.removeAll()
        order.removeAll()
    }

    private mutating func touch(_ key: Key) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}
