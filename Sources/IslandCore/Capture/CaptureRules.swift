import CoreGraphics
import Foundation

/// What a capture was, for the card's title.
public enum CaptureMode: Equatable, Sendable {
    case area
    case window(app: String)
    case fullscreen

    public var title: String {
        switch self {
        case .area: return "Area"
        case .window(let app): return "Window: \(app)"
        case .fullscreen: return "Fullscreen"
        }
    }
}

/// File names. Neither starts with "Screenshot ", so the screenshot folder watcher never adds them to the tray again.
public enum CaptureNaming {
    public static func savedName(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        "Island Screenshot \(stamp(date, calendar)).png"
    }

    public static func trayName(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        "Island Capture \(stamp(date, calendar)).png"
    }

    /// `name` in `folder`, or with " 2", " 3" and so on before the extension while `exists` says it is taken.
    public static func unique(_ name: String, in folder: URL, exists: (URL) -> Bool) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name)
        var number = 2
        while exists(url) {
            url = folder.appendingPathComponent("\(base) \(number).\(ext)")
            number += 1
        }
        return url
    }

    /// "2026-10-05 at 14.03.22": 24 hour, whatever the locale.
    private static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d at %02d.%02d.%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}

public enum CaptureText {
    /// The card's second line: "1440 × 900 · Copied", "· Saved" once saved, the size alone otherwise.
    public static func detail(size: CGSize, copied: Bool, saved: Bool) -> String {
        let dimensions = "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
        if saved { return "\(dimensions) · Saved" }
        return copied ? "\(dimensions) · Copied" : dimensions
    }
}

/// When the capture card closes (spec "The capture card"): `autoClose` after it opens (nil: only when closed), never
/// while the pointer is over it, and `afterLeaving` after the pointer leaves.
public struct CaptureCardPolicy: Equatable, Sendable {
    public static let afterLeaving: TimeInterval = 2

    public var autoClose: TimeInterval?
    public private(set) var closesAt: Date?
    public private(set) var isHovered = false

    public init(autoClose: TimeInterval?) {
        self.autoClose = autoClose
    }

    /// A capture opened (or replaced) the card; `hovered` when the pointer is already over the island.
    public mutating func opened(at now: Date, hovered: Bool = false) {
        isHovered = hovered
        closesAt = hovered ? nil : autoClose.map { now.addingTimeInterval($0) }
    }

    public mutating func hover(_ inside: Bool, at now: Date) {
        isHovered = inside
        closesAt = inside || autoClose == nil ? nil : now.addingTimeInterval(Self.afterLeaving)
    }

    public func shouldClose(at now: Date) -> Bool {
        closesAt.map { now >= $0 } ?? false
    }
}

/// The Capture settings, with the spec's defaults.
public struct CaptureOptions: Equatable, Sendable {
    public var freezeScreen = false
    public var windowShadow = true
    public var hideDesktopIcons = false
    public var copyAfterCapture = true
    /// nil: the card stays until closed.
    public var cardSeconds: TimeInterval? = 6
    /// nil: the macOS screenshot folder.
    public var saveFolder: URL?

    /// The Settings picker's choices; 0 is "Until I close it".
    public static let cardChoices: [TimeInterval] = [3, 6, 10, 0]

    public init() {}
}

/// The last area captured, for Retake: CoreGraphics global points and the display it was on.
public struct CaptureArea: Equatable, Sendable {
    public var rect: CGRect
    public var displayID: UInt32

    public init(rect: CGRect, displayID: UInt32) {
        self.rect = rect
        self.displayID = displayID
    }

    public var stored: String {
        "\(Double(rect.minX)),\(Double(rect.minY)),\(Double(rect.width)),\(Double(rect.height)),\(displayID)"
    }

    public init?(stored: String) {
        let parts = stored.split(separator: ",").map(String.init)
        guard parts.count == 5, let x = Double(parts[0]), let y = Double(parts[1]), let w = Double(parts[2]),
              let h = Double(parts[3]), let id = UInt32(parts[4]), w > 0, h > 0 else { return nil }
        self.init(rect: CGRect(x: x, y: y, width: w, height: h), displayID: id)
    }

    /// The display to retake it on: the same display, with the whole area still on it; nil falls back to Area mode.
    public func resolve(in displays: [CaptureDisplay]) -> CaptureDisplay? {
        displays.first { $0.id == displayID && $0.frame.contains(rect) }
    }
}
