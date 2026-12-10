import Foundation

/// Where "Your photos" draws its break backgrounds from (`breaks.photos.source`).
public enum PhotoSource: String, CaseIterable, Sendable {
    case favorites, album, library

    public static let prefDefault = PhotoSource.favorites

    public var title: String {
        switch self {
        case .favorites: return "Favorites"
        case .album: return "An album"
        case .library: return "All photos"
        }
    }
}

/// The order Your photos shows in: one shuffled pass through the source, then another that never starts with the
/// photo just shown. Saved as "source|seed|position|count|last" (`breaks.photos.rotation`), never a list of
/// identifiers: the order is recomputed from the seed on each call, and `last` is an index into the source.
public struct PhotoRotation: Equatable, Sendable {
    private var source = ""
    private var seed: UInt64 = 0
    private var position = 0
    private var count = 0
    private var last: Int?
    private var hasPass = false

    public init(stored: String) {
        let parts = stored.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, let seed = UInt64(parts[1]), let position = Int(parts[2]), let count = Int(parts[3]),
              count > 0, (0...count).contains(position) else { return }
        var last: Int?
        if !parts[4].isEmpty {
            guard let value = Int(parts[4]), (0..<count).contains(value) else { return }
            last = value
        }
        self.source = parts[0]
        self.seed = seed
        self.position = position
        self.count = count
        self.last = last
        hasPass = true
    }

    public var stored: String {
        guard hasPass else { return "" }
        return [source, String(seed), String(position), String(count), last.map(String.init) ?? ""].joined(separator: "|")
    }

    /// The index of the next photo among `count` candidates of `source` ("favorites", "album:<id>"), taking it.
    /// Nil, with nothing changed, when there are none.
    public mutating func next<G: RandomNumberGenerator>(count: Int, source: String, using generator: inout G) -> Int? {
        guard count > 0 else { return nil }
        startPassIfNeeded(count: count, source: source, using: &generator)
        let index = Self.order(seed: seed, count: count)[position]
        position += 1
        last = index
        return index
    }

    /// The index `next` will return, without taking it.
    public mutating func peek<G: RandomNumberGenerator>(count: Int, source: String, using generator: inout G) -> Int? {
        guard count > 0 else { return nil }
        startPassIfNeeded(count: count, source: source, using: &generator)
        return Self.order(seed: seed, count: count)[position]
    }

    /// A new pass starts when the last one is used up or the source changed. Its seed comes from `generator`; if
    /// that order opens with the photo just shown, the seed is nudged to the next one until it does not (a stand-in
    /// for swapping the first photo with a later one, which a seed alone could not record). One photo is exempt.
    private mutating func startPassIfNeeded<G: RandomNumberGenerator>(count: Int, source: String, using generator: inout G) {
        if hasPass, position < self.count, self.count == count, self.source == source { return }
        self.source = source
        self.count = count
        position = 0
        hasPass = true
        var candidate = generator.next()
        if count > 1, let last {
            var tries = 0
            while Self.order(seed: candidate, count: count)[0] == last, tries < 64 {
                candidate &+= 1
                tries += 1
            }
        }
        seed = candidate
    }

    /// A Fisher-Yates shuffle of 0..<count driven by a SplitMix64 seeded with `seed`.
    static func order(seed: UInt64, count: Int) -> [Int] {
        var generator = PhotoSplitMix64(seed: seed)
        var indices = Array(0..<count)
        if count > 1 {
            for i in stride(from: count - 1, to: 0, by: -1) {
                indices.swapAt(i, Int(generator.next() % UInt64(i + 1)))
            }
        }
        return indices
    }
}

struct PhotoSplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Which art a break shows: Your photos shows the prepared photo and otherwise a landscape, so the break screen never
/// waits on Photos. The dimmed desktop has none.
public enum BreakArtChoice {
    public static func key(background: BreakBackground, photo: String?, landscape: () -> String?) -> String? {
        switch background {
        case .landscapes: return landscape()
        case .photos: return photo ?? landscape()
        case .dimmedDesktop: return nil
        }
    }
}

/// How a photo is named in `BreakArtLibrary`: "photo:" and its Photos local identifier.
public enum PhotoArt {
    public static let keyPrefix = "photo:"

    public static func key(localIdentifier: String) -> String { keyPrefix + localIdentifier }

    public static func localIdentifier(fromKey key: String) -> String? {
        guard key.hasPrefix(keyPrefix), key.count > keyPrefix.count else { return nil }
        return String(key.dropFirst(keyPrefix.count))
    }
}
