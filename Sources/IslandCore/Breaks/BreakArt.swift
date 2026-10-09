import Foundation

/// One of Island's engraved landscapes for the break screen (2026-10-09 break backgrounds spec).
public struct BreakArtEntry: Equatable, Sendable {
    public let slug: String
    /// The black scrim behind the centre content that gives white text 4.5:1 on this image, measured by
    /// `scripts/break-art/contrast.swift` (Task 4 writes the measured values).
    public let centreScrim: Double

    public init(slug: String, centreScrim: Double) {
        self.slug = slug
        self.centreScrim = centreScrim
    }
}

public enum BreakArt {
    public static let folder = "BreakArt"
    public static let fileExtension = "heic"
    public static let edgeScrim = 0.25
    public static let minimumCentreScrim = 0.45
    public static let maximumCentreScrim = 0.75
    /// How far the image grows over a break.
    public static let drift = 0.03

    /// In the spec's order. Centre scrims are placeholders until Task 4 measures the finals.
    public static let catalog: [BreakArtEntry] = [
        "alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten", "dolomites", "patagonia", "ha-long-bay",
        "highlands", "desert-rider", "santorini", "iceland-falls",
    ].map { BreakArtEntry(slug: $0, centreScrim: minimumCentreScrim) }

    public static var slugs: [String] { catalog.map(\.slug) }

    public static func entry(_ slug: String) -> BreakArtEntry? { catalog.first { $0.slug == slug } }

    /// The opacity of the radial layer that, over the edge scrim, darkens the centre to `centre`.
    public static func radialScrim(centre: Double) -> Double {
        max(0, 1 - (1 - centre) / (1 - edgeScrim))
    }

    /// The image's scale at `progress` (0 at the break's start, 1 at its end); none with Reduce Motion.
    public static func driftScale(progress: Double, reduceMotion: Bool) -> Double {
        reduceMotion ? 1 : 1 + drift * min(1, max(0, progress))
    }
}

/// What a break screen shows behind its content (`breaks.background`).
public enum BreakBackground: String, CaseIterable, Sendable {
    case landscapes, dimmedDesktop

    public static let prefDefault = BreakBackground.landscapes

    public var title: String {
        switch self {
        case .landscapes: return "Landscapes"
        case .dimmedDesktop: return "Dimmed desktop"
        }
    }
}

/// The order the landscapes show in: a shuffled pass through the catalog, then another that never starts with the
/// image just shown. Saved as "last|queue,in,order" (`breaks.art.queue`).
public struct BreakArtRotation: Equatable, Sendable {
    public let catalog: [String]
    public private(set) var queue: [String]
    public private(set) var last: String?

    public init(catalog: [String] = BreakArt.slugs, stored: String = "") {
        self.catalog = catalog
        let parts = stored.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let lastPart = parts.first ?? ""
        last = catalog.contains(lastPart) ? lastPart : nil
        var seen = Set<String>()
        let rest = parts.count > 1 ? parts[1] : ""
        queue = rest.split(separator: ",").map(String.init).filter { catalog.contains($0) && seen.insert($0).inserted }
    }

    public var stored: String { (last ?? "") + "|" + queue.joined(separator: ",") }

    public mutating func next<G: RandomNumberGenerator>(using generator: inout G) -> String? {
        refillIfEmpty(using: &generator)
        guard !queue.isEmpty else { return nil }
        let slug = queue.removeFirst()
        last = slug
        return slug
    }

    /// The image `next` will return, without taking it.
    public mutating func peek<G: RandomNumberGenerator>(using generator: inout G) -> String? {
        refillIfEmpty(using: &generator)
        return queue.first
    }

    private mutating func refillIfEmpty<G: RandomNumberGenerator>(using generator: inout G) {
        guard queue.isEmpty, !catalog.isEmpty else { return }
        var fresh = catalog.shuffled(using: &generator)
        if fresh.count > 1, fresh.first == last {
            fresh.swapAt(0, Int.random(in: 1..<fresh.count, using: &generator))
        }
        queue = fresh
    }
}
