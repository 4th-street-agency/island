import CoreGraphics

/// One display as capture sees it: its frame in CoreGraphics global points (top-left origin of the main display,
/// negative to its left and above it) and its backing scale.
public struct CaptureDisplay: Equatable, Sendable {
    public var id: UInt32
    public var frame: CGRect
    public var scale: CGFloat

    public init(id: UInt32, frame: CGRect, scale: CGFloat) {
        self.id = id
        self.frame = frame
        self.scale = scale
    }
}

/// Coordinates for capture. AppKit puts the origin at the bottom left of the main display; CoreGraphics and
/// ScreenCaptureKit at its top left. Every rect here is CoreGraphics global points unless named local or pixel.
public enum CaptureGeometry {
    public static func cgPoint(fromAppKit point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    public static func cgRect(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func appKitRect(fromCG rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func display(containing point: CGPoint, in displays: [CaptureDisplay]) -> CaptureDisplay? {
        displays.first { $0.frame.contains(point) }
    }

    /// The part of `rect` on `display`; empty when none of it is.
    public static func clamp(_ rect: CGRect, to display: CaptureDisplay) -> CGRect {
        let clipped = rect.standardized.intersection(display.frame)
        return clipped.isNull ? .zero : clipped
    }

    /// `rect` relative to the display's top-left corner, in points (ScreenCaptureKit's `sourceRect`).
    public static func localRect(_ rect: CGRect, on display: CaptureDisplay) -> CGRect {
        rect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    }

    /// `rect` in the display's pixels, rounded to whole pixels: the crop of a still of that display.
    public static func pixelRect(_ rect: CGRect, on display: CaptureDisplay) -> CGRect {
        let local = localRect(rect, on: display)
        let scale = display.scale
        return CGRect(x: (local.minX * scale).rounded(), y: (local.minY * scale).rounded(),
                      width: (local.width * scale).rounded(), height: (local.height * scale).rounded())
    }

    /// The `side` by `side` points the magnifier enlarges, centred on `point`, moved to stay inside the display, in
    /// local points.
    public static func magnifierSource(around point: CGPoint, on display: CaptureDisplay, side: CGFloat = 15) -> CGRect {
        let local = CGPoint(x: point.x - display.frame.minX, y: point.y - display.frame.minY)
        let x = min(max(local.x - side / 2, 0), display.frame.width - side)
        let y = min(max(local.y - side / 2, 0), display.frame.height - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }

    /// Live mode's magnifier source (stress test item 5: a whole display every 0.5 s): a `side` square centred on
    /// `point`, moved to stay on the display, in global points.
    public static func liveRegion(around point: CGPoint, on display: CaptureDisplay, side: CGFloat = 160) -> CGRect {
        let bounds = display.frame
        let side = min(side, bounds.width, bounds.height)
        let x = min(max(point.x - side / 2, bounds.minX), bounds.maxX - side)
        let y = min(max(point.y - side / 2, bounds.minY), bounds.maxY - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }

    /// The pixels of `source` (local points, from `magnifierSource`) in a still of `stillArea` (local points: the whole
    /// display, or a live region) at `scale`; nil when the still does not cover all of it.
    public static func magnifierCrop(source: CGRect, stillArea: CGRect, scale: CGFloat) -> CGRect? {
        guard stillArea.contains(source) else { return nil }
        return CGRect(x: ((source.minX - stillArea.minX) * scale).rounded(),
                      y: ((source.minY - stillArea.minY) * scale).rounded(),
                      width: (source.width * scale).rounded(), height: (source.height * scale).rounded())
    }

    /// A thumbnail's pixel size: `size` (pixels) fitted inside `box` (points) at `scale`, never enlarged (stress test
    /// item 3: the card decoded a full size capture for a 150 by 96 point box).
    public static func thumbnailPixels(for size: CGSize, fitting box: CGSize, scale: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let fit = min(1, box.width * scale / size.width, box.height * scale / size.height)
        return CGSize(width: max(1, (size.width * fit).rounded()), height: max(1, (size.height * fit).rounded()))
    }

    /// The longest side, in pixels, of a thumbnail that fits `box` at `scale`, for decoders that take one number.
    public static func thumbnailMaxPixel(fitting box: CGSize, scale: CGFloat) -> Int {
        Int((max(box.width, box.height) * scale).rounded())
    }

    /// `rect` moved by `dx`, `dy`, then moved back inside the display; its size never changes.
    public static func nudged(_ rect: CGRect, dx: CGFloat, dy: CGFloat, within display: CaptureDisplay) -> CGRect {
        let bounds = display.frame
        let x = min(max(rect.minX + dx, bounds.minX), bounds.maxX - rect.width)
        let y = min(max(rect.minY + dy, bounds.minY), bounds.maxY - rect.height)
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }
}

/// A window as `CGWindowListCopyWindowInfo` reports it, front to back.
public struct CaptureWindowInfo: Equatable, Sendable {
    public var id: UInt32
    public var frame: CGRect
    public var app: String
    public var layer: Int
    public var ownerPID: Int32

    public init(id: UInt32, frame: CGRect, app: String, layer: Int, ownerPID: Int32) {
        self.id = id
        self.frame = frame
        self.app = app
        self.layer = layer
        self.ownerPID = ownerPID
    }
}

extension CaptureGeometry {
    /// The frontmost normal (layer 0) window under `point`, Island's own Settings and editor windows included.
    public static func window(at point: CGPoint, in windows: [CaptureWindowInfo]) -> CaptureWindowInfo? {
        windows.first { $0.layer == 0 && $0.frame.contains(point) }
    }

    /// Whether an Island window at window `layer` is left out of captures and recordings: its chrome (the island, the
    /// rail, overlays, HUDs) sits above the normal layer and is hidden; its normal windows, like Settings, are captured
    /// as any app's are (Isaac 2026-11-17: he could not screenshot Settings).
    public static func hidesOwnWindow(layer: Int) -> Bool { layer != 0 }
}
