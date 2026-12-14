import CoreGraphics
import Foundation

/// One entry of the CoreGraphics window list, in CG (top-left) space.
public struct LayoutWindow: Equatable, Sendable {
    public var id: UInt32
    public var pid: Int32
    public var frame: CGRect
    public var layer: Int
    public var alpha: Double
    public var title: String?

    public init(id: UInt32, pid: Int32, frame: CGRect, layer: Int = 0, alpha: Double = 1, title: String? = nil) {
        self.id = id
        self.pid = pid
        self.frame = frame
        self.layer = layer
        self.alpha = alpha
        self.title = title
    }

    /// Reads one `CGWindowListCopyWindowInfo` dictionary. Nil without a number, owner pid or bounds.
    public init?(info: [String: Any]) {
        guard let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let x = (bounds["X"] as? NSNumber)?.doubleValue,
              let y = (bounds["Y"] as? NSNumber)?.doubleValue,
              let width = (bounds["Width"] as? NSNumber)?.doubleValue,
              let height = (bounds["Height"] as? NSNumber)?.doubleValue
        else { return nil }
        let name = info[kCGWindowName as String] as? String
        self.init(id: number, pid: pid, frame: CGRect(x: x, y: y, width: width, height: height),
                  layer: (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                  alpha: (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
                  title: (name?.isEmpty ?? true) ? nil : name)
    }
}

/// What the accessibility API says about one window of an app.
public struct AXWindowSnapshot: Equatable, Sendable {
    public var frame: CGRect
    public var title: String?
    public var standard: Bool
    public var settable: Bool
    public var minimized: Bool
    public var fullScreen: Bool

    public init(frame: CGRect, title: String? = nil, standard: Bool = true, settable: Bool = true,
                minimized: Bool = false, fullScreen: Bool = false) {
        self.frame = frame
        self.title = title
        self.standard = standard
        self.settable = settable
        self.minimized = minimized
        self.fullScreen = fullScreen
    }
}

public enum WindowLayoutPicker {
    public static let minSide: CGFloat = 80
    public static let matchTolerance: CGFloat = 2

    /// The windows a layout may move, front to back as listed: layer 0, visible, big enough, not Island's, and
    /// mostly on `screen` (its overlap there at least as large as on any other of `screens`). All CG space.
    public static func candidates(_ windows: [LayoutWindow], ownPID: Int32, screen: CGRect,
                                  screens: [CGRect]) -> [LayoutWindow] {
        windows.filter { window in
            guard window.layer == 0, window.alpha > 0, window.pid != ownPID,
                  window.frame.width >= minSide, window.frame.height >= minSide else { return false }
            let here = overlapArea(window.frame, screen)
            guard here > 0 else { return false }
            return screens.allSatisfy { overlapArea(window.frame, $0) <= here }
        }
    }

    /// Pairs candidates with their AX windows, in candidate order, until `limit`. A candidate matches an AX
    /// window of its app that is standard, settable, not minimized or full screen, unused, and within 2 pt on
    /// every edge. Several matches: the same title wins, else AX order. No match: the candidate is skipped.
    public static func assign(_ candidates: [LayoutWindow], ax: [Int32: [AXWindowSnapshot]],
                              limit: Int) -> [(window: LayoutWindow, axIndex: Int)] {
        var used = Set<[Int]>()
        var result: [(window: LayoutWindow, axIndex: Int)] = []
        for window in candidates {
            if result.count >= limit { break }
            guard let snapshots = ax[window.pid] else { continue }
            let matches = snapshots.indices.filter { index in
                let snapshot = snapshots[index]
                return !used.contains([Int(window.pid), index]) && snapshot.standard && snapshot.settable
                    && !snapshot.minimized && !snapshot.fullScreen && near(snapshot.frame, window.frame)
            }
            let chosen = matches.first { index in
                window.title != nil && snapshots[index].title == window.title
            } ?? matches.first
            guard let index = chosen else { continue }
            used.insert([Int(window.pid), index])
            result.append((window, index))
        }
        return result
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= matchTolerance && abs(a.minY - b.minY) <= matchTolerance
            && abs(a.width - b.width) <= matchTolerance && abs(a.height - b.height) <= matchTolerance
    }

    private static func overlapArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let overlap = a.intersection(b)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
}
