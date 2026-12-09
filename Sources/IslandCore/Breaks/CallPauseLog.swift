import Foundation

/// What made breaks pause for a call, for the pause log (Isaac 2026-12-09: Island had no log to say why it thought he
/// was on a call). Never carries a calendar event's title.
public enum CallPauseCause: Equatable, Sendable {
    /// `app` has recorded for `CallHold.sustained` seconds and still does.
    case microphone(app: String)
    /// `app` recorded, let go of the microphone and still plays audio (a muted call).
    case stillPlaying(app: String)
    case camera
    /// The three minutes `CallHold.hold` after the last signal.
    case holdAfterMicrophone, holdAfterCamera, holdAfterAnswer
    /// A calendar call (`EventPicker.isCall`) is in progress.
    case calendar
    /// `island://debug?breaks=call`.
    case test

    public var text: String {
        switch self {
        case .microphone(let app): "\(app) has used the microphone for \(Int(CallHold.sustained)) seconds."
        case .stillPlaying(let app): "\(app) stopped recording but is still playing audio."
        case .camera: "a camera is on."
        case .holdAfterMicrophone: "holding 3 minutes after an app last used the microphone."
        case .holdAfterCamera: "holding 3 minutes after the camera was last on."
        case .holdAfterAnswer: "holding 3 minutes after a call was answered from a break."
        case .calendar: "a calendar meeting with a join link and other people in it is under way."
        case .test: "a test call (debug)."
        }
    }
}

/// Turns the call pause's cause, read every tick, into log lines: one when it starts, one when its cause changes and
/// one when it ends.
public struct CallPauseLog: Sendable {
    private var cause: CallPauseCause?
    private var since: Date?

    public init() {}

    public mutating func update(cause next: CallPauseCause?, now: Date, timeZone: TimeZone = .current) -> [String] {
        guard next != cause else { return [] }
        defer { cause = next }
        let stamp = Self.stamp(now, timeZone: timeZone)
        guard let next else {
            let length = since.map { now.timeIntervalSince($0) } ?? 0
            since = nil
            return ["\(stamp)  Call pause ended after \(Self.duration(length))."]
        }
        if cause == nil {
            since = now
            return ["\(stamp)  Breaks paused for a call: \(next.text)"]
        }
        return ["\(stamp)  Still paused: \(next.text)"]
    }

    static func stamp(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    /// "42 s", "3 min 30 s", "3 h 5 min".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m > 0 { return s > 0 ? "\(m) min \(s) s" : "\(m) min" }
        return "\(s) s"
    }
}

extension CallPauseLog {
    /// Past this the oldest lines go, down to half of it. A line is about 100 bytes, so that is thousands of pauses.
    public static let maxBytes = 256 * 1024

    /// Appends `lines` to the file at `url`, making its folder if needed. Errors are dropped: the log is a help, not
    /// something a break should ever fail on.
    public static func append(_ lines: [String], to url: URL, maxBytes: Int = maxBytes) {
        guard !lines.isEmpty else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        text += lines.map { $0 + "\n" }.joined()
        if text.utf8.count > maxBytes {
            // Keep whole lines from the newest end, up to half the limit.
            var kept: [Substring] = []
            var size = 0
            for line in text.split(separator: "\n").reversed() {
                size += line.utf8.count + 1
                if size > maxBytes / 2 { break }
                kept.append(line)
            }
            text = kept.reversed().map { $0 + "\n" }.joined()
        }
        try? Data(text.utf8).write(to: url, options: .atomic)
    }
}
