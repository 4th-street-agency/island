import Foundation

/// What to do with a title that is too long for its slot (the `island.longTitles` setting).
public enum LongTitleMode: String, CaseIterable, Sendable {
    /// Static for a moment, then slide through the rest of the text like a stock ticker (default).
    case scroll
    /// Drop the title and keep the symbol.
    case icon

    public static let prefDefault = LongTitleMode.scroll

    /// Anything unrecognised (an empty or hand-edited value) is the default.
    public init(pref: String) { self = LongTitleMode(rawValue: pref) ?? .scroll }

    /// What the view does when the title does not fit. Reduce Motion behaves like icon mode. `canHide` is false when
    /// nothing else stands in for the title (no symbol beside it): then it is clipped, never removed.
    public func behavior(reduceMotion: Bool, canHide: Bool) -> TitleOverflowBehavior {
        if self == .scroll, !reduceMotion { return .scroll }
        return canHide ? .hide : .clip
    }
}

public enum TitleOverflowBehavior: Equatable, Sendable { case scroll, hide, clip }

/// The timing of the title ticker: one cycle is a static hold, a slide left until the end of the text is visible, a
/// hold, a fade out, and a fade back in at the start. Pure, so the view only draws what this returns.
public enum TitleTicker {
    public static let startHold = 1.5
    /// Points per second.
    public static let speed = 30.0
    public static let endHold = 1.0
    public static let fadeOut = 0.2
    public static let fadeIn = 0.2
    /// Width of the soft edge where text runs out of the frame, in points.
    public static let edgeFadeWidth = 8.0
    /// Layout rounding below this is not overflow.
    public static let tolerance = 0.5

    public struct Frame: Equatable, Sendable {
        /// How far the text has slid left, 0 up to the overflow.
        public var offset: Double
        public var opacity: Double
    }

    /// How much of the text is past the frame's trailing edge.
    public static func overflow(textWidth: Double, frameWidth: Double) -> Double {
        max(0, textWidth - frameWidth)
    }

    public static func needsScrolling(textWidth: Double, frameWidth: Double) -> Bool {
        textWidth > 0 && overflow(textWidth: textWidth, frameWidth: frameWidth) > tolerance
    }

    /// Seconds for one pass; 0 when the text fits.
    public static func cycleLength(textWidth: Double, frameWidth: Double) -> Double {
        let overflow = overflow(textWidth: textWidth, frameWidth: frameWidth)
        guard overflow > 0 else { return 0 }
        return startHold + overflow / speed + endHold + fadeOut + fadeIn
    }

    /// How long a ticker limited to `cycles` scrolls before it rests at the start; nil when it never stops.
    public static func scrollingTime(cycles: Int?, textWidth: Double, frameWidth: Double) -> Double? {
        cycles.map { Double(max(0, $0)) * cycleLength(textWidth: textWidth, frameWidth: frameWidth) }
    }

    /// Offset and opacity `elapsed` seconds after the ticker started (time before that counts as the start). With
    /// `cycles` it runs that many and then rests at the start (the compact title, 2026-10-30); nil repeats forever.
    public static func frame(elapsed: Double, textWidth: Double, frameWidth: Double, cycles: Int? = nil) -> Frame {
        let overflow = overflow(textWidth: textWidth, frameWidth: frameWidth)
        guard overflow > 0, elapsed > 0 else { return Frame(offset: 0, opacity: 1) }
        if let limit = scrollingTime(cycles: cycles, textWidth: textWidth, frameWidth: frameWidth), elapsed >= limit {
            return Frame(offset: 0, opacity: 1)
        }
        let cycle = cycleLength(textWidth: textWidth, frameWidth: frameWidth)
        var t = elapsed.truncatingRemainder(dividingBy: cycle)
        if t <= startHold { return Frame(offset: 0, opacity: 1) }
        t -= startHold
        let travel = overflow / speed
        if t <= travel { return Frame(offset: t * speed, opacity: 1) }
        t -= travel
        if t <= endHold { return Frame(offset: overflow, opacity: 1) }
        t -= endHold
        if t <= fadeOut { return Frame(offset: overflow, opacity: 1 - t / fadeOut) }
        t -= fadeOut
        return Frame(offset: 0, opacity: min(1, t / fadeIn))
    }

    /// How strongly each edge fades, 0 to 1, ramping over `edgeFadeWidth`: the leading edge once the text has slid
    /// away from the start, the trailing edge while text remains past the frame.
    public static func edgeFade(offset: Double, overflow: Double) -> (leading: Double, trailing: Double) {
        guard overflow > 0 else { return (0, 0) }
        let leading = min(1, max(0, offset) / edgeFadeWidth)
        let trailing = min(1, max(0, overflow - offset) / edgeFadeWidth)
        return (leading, trailing)
    }
}
