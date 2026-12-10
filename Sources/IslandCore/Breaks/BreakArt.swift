import Foundation

/// Island's engraved landscapes for the break screen (2026-10-09 break backgrounds spec), and the light frosted
/// glass the break's text sits on over them (glass A, Isaac 2026-10-09).
public enum BreakArt {
    public static let folder = "BreakArt"
    public static let fileExtension = "heic"
    /// How far the image grows over a break.
    public static let drift = 0.03

    /// In the spec's order.
    public static let slugs: [String] = [
        "alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten", "dolomites", "patagonia", "ha-long-bay",
        "highlands", "desert-rider", "santorini", "iceland-falls",
    ]

    public static func contains(_ slug: String) -> Bool { slugs.contains(slug) }

    /// The glass: the image blurred, under this cream at this opacity. The break's text, bar and pills draw in ink.
    public static let glassTintHex = "#FAF5E8"
    public static let glassTintOpacity = 0.62
    public static let inkHex = "#17264D"

    /// The relative luminance of the glass over an image whose blurred luminance behind it is `behind`.
    public static func glassLuminance(behind: Double) -> Double {
        (1 - glassTintOpacity) * behind + glassTintOpacity * luminance(hex: glassTintHex)
    }

    /// The ink's contrast ratio on the glass over `behind`.
    public static func inkContrast(behind: Double) -> Double {
        (glassLuminance(behind: behind) + 0.05) / (luminance(hex: inkHex) + 0.05)
    }

    /// WCAG relative luminance of a "#RRGGBB" colour.
    static func luminance(hex: String) -> Double {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        func channel(_ shift: UInt32) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /// The image's scale at `progress` (0 at the break's start, 1 at its end); none with Reduce Motion or with the
    /// slow zoom turned off (`breaks.art.zoom`).
    public static func driftScale(progress: Double, reduceMotion: Bool, zoom: Bool = true) -> Double {
        reduceMotion || !zoom ? 1 : 1 + drift * min(1, max(0, progress))
    }
}

/// What a break screen shows behind its content (`breaks.background`).
public enum BreakBackground: String, CaseIterable, Sendable {
    case landscapes, photos, dimmedDesktop

    public static let prefDefault = BreakBackground.landscapes

    public var title: String {
        switch self {
        case .landscapes: return "Landscapes"
        case .photos: return "Your photos"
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

/// The break screen's progress bar (Isaac 2026-10-09: it glides instead of stepping). The screen redraws once a second;
/// each time, the bar heads for where the break will be a second later and takes exactly that second to get there,
/// so it moves without stopping and nothing redraws between ticks.
public enum BreakBar {
    public static let glideDuration: TimeInterval = 1

    /// How much of the break has passed at `now`, 0 to 1.
    public static func fraction(startedAt: Date, endsAt: Date, at now: Date) -> Double {
        let total = endsAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(startedAt) / total))
    }

    /// Where the bar glides to from the tick at `now`.
    public static func glideTarget(startedAt: Date, endsAt: Date, at now: Date) -> Double {
        fraction(startedAt: startedAt, endsAt: endsAt, at: now.addingTimeInterval(glideDuration))
    }
}
