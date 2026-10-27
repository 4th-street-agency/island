import CoreGraphics
import Foundation

/// Screen recording, Island Capture piece 4 (2026-10-26 spec).
public enum RecordingPhase: Equatable, Sendable {
    case idle
    case countdown(endsAt: Date)
    /// The countdown ended and the recorder is starting (it takes a moment).
    case starting
    /// Stop was pressed while starting: stop as soon as the recorder has started (final review C1).
    case stopRequested
    case recording(startedAt: Date)
    /// Stopped, the file still being written.
    case finishing
}

public enum RecordingEvent: Equatable, Sendable {
    /// The countdown ended: start recording now.
    case begin
    /// Stopped during the countdown: nothing was recorded.
    case cancelled
    /// Stopped while recording, after `duration` seconds.
    case end(duration: TimeInterval)
}

/// Countdown, recording, finishing. A start while anything is underway is ignored.
public struct RecordingMachine: Equatable, Sendable {
    public private(set) var phase: RecordingPhase = .idle

    public init() {}

    public mutating func start(now: Date, countdown: TimeInterval) {
        guard phase == .idle else { return }
        phase = .countdown(endsAt: now.addingTimeInterval(max(0, countdown)))
    }

    public mutating func tick(now: Date) -> RecordingEvent? {
        guard case .countdown(let endsAt) = phase, now >= endsAt else { return nil }
        phase = .starting
        return .begin
    }

    /// The recorder started. Recording runs from now, or, if stop was pressed meanwhile, ends at once.
    public mutating func started(now: Date) -> RecordingEvent? {
        switch phase {
        case .starting:
            phase = .recording(startedAt: now)
            return nil
        case .stopRequested:
            phase = .finishing
            return .end(duration: 0)
        default:
            return nil
        }
    }

    /// The recorder could not start: nothing was recorded.
    public mutating func startFailed() {
        if phase == .starting || phase == .stopRequested { phase = .idle }
    }

    public mutating func stop(now: Date) -> RecordingEvent? {
        switch phase {
        case .countdown:
            phase = .idle
            return .cancelled
        case .recording(let startedAt):
            phase = .finishing
            return .end(duration: max(0, now.timeIntervalSince(startedAt)))
        case .starting:
            phase = .stopRequested
            return nil
        case .idle, .finishing, .stopRequested:
            return nil
        }
    }

    /// The file is written (or failed): ready for the next recording.
    public mutating func finished() {
        phase = .idle
    }
}

/// A recording's frame size: the display's point size (a 5K display records at 2560 by 1440), even, as H.264 needs.
public struct RecordingSize: Equatable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public static func pixels(forPoints size: CGSize) -> RecordingSize {
        func even(_ value: CGFloat) -> Int {
            let rounded = Int(value.rounded())
            return max(2, rounded % 2 == 0 ? rounded : rounded + 1)
        }
        let width = Int(size.width.rounded(.down))
        return RecordingSize(width: max(2, width % 2 == 0 ? width : width - 1), height: even(size.height))
    }
}

public enum RecordingNaming {
    /// "Island Recording 2026-10-26 at 10.03.22.mp4"; never starts with "Screenshot " or "Screen Recording ", so the
    /// screenshot folder watcher never picks it up.
    public static func trayName(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        "Island Recording \(CaptureNaming.stamp(date, calendar)).mp4"
    }
}

public enum RecordingText {
    /// "0:07", "1:42", "1:02:03".
    public static func elapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// The card's second line: "1:42 · 24 MB · Copied".
    public static func detail(duration: TimeInterval, bytes: Int64, copied: Bool) -> String {
        let megabytes = Double(bytes) / 1_000_000
        let size = megabytes < 10 ? String(format: "%.1f MB", megabytes) : "\(Int(megabytes.rounded())) MB"
        let text = "\(elapsed(duration)) · \(size)"
        return copied ? "\(text) · Copied" : text
    }
}

/// Where the face bubble sits, in AppKit screen coordinates (y up): where it was left (`capture.bubble.origin`,
/// "x,y") if the whole bubble still fits in what is being recorded, else 32 pt in from the bottom left of it.
public enum BubblePlacement {
    public static let diameter: CGFloat = 180
    public static let margin: CGFloat = 32

    public static func origin(saved: String, area: CGRect) -> CGPoint {
        let parts = saved.split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 {
            let frame = CGRect(x: parts[0], y: parts[1], width: diameter, height: diameter)
            if area.contains(frame) { return frame.origin }
        }
        return CGPoint(x: area.minX + margin, y: area.minY + margin)
    }

    public static func stored(_ origin: CGPoint) -> String {
        "\(Int(origin.x.rounded())),\(Int(origin.y.rounded()))"
    }
}

/// What a recording does about the microphone before it starts (final review I2).
public enum RecordingInputs {
    public enum Permission: Equatable, Sendable { case allowed, notAsked, denied }
    public enum Microphone: Equatable, Sendable {
        case use
        /// Ask macOS first (the prompt shows during the countdown).
        case ask
        /// Record without it and say so.
        case skipAndWarn
        case skip
    }

    public static func microphone(wanted: Bool, status: Permission) -> Microphone {
        guard wanted else { return .skip }
        switch status {
        case .allowed: return .use
        case .notAsked: return .ask
        case .denied: return .skipAndWarn
        }
    }
}
