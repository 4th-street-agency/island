import CoreGraphics

/// What a drag draws, shared by the screenshot editor and live markup (Isaac 2026-12-21: "live annotation").
public enum MarkDrag {
    /// The shape a drag from `start` to `end` draws so far; `finished` smooths pencil and highlighter strokes.
    /// Nil for tools that do not draw by dragging.
    public static func shape(tool: MarkTool, start: CGPoint, points: [CGPoint], end: CGPoint, shift: Bool,
                             finished: Bool, arrowStyle: ArrowStyle) -> MarkShape? {
        func box(_ make: (CGRect) -> MarkShape) -> MarkShape {
            make(MarkGeometry.rect(from: start, to: shift ? MarkGeometry.squared(from: start, to: end) : end))
        }
        let tip = shift ? MarkGeometry.snapped45(from: start, to: end) : end
        switch tool {
        case .arrow:
            let bend = arrowStyle == .curved ? MarkGeometry.defaultBend(start: start, end: tip) : nil
            return .arrow(start: start, end: tip, bend: bend, style: arrowStyle)
        case .rectangle: return box { .rectangle($0, filled: false) }
        case .filledRectangle: return box { .rectangle($0, filled: true) }
        case .ellipse: return box { .ellipse($0) }
        case .line: return .line(start: start, end: tip)
        case .pencil, .highlighter:
            let path = shift ? [start, end] : (finished ? MarkGeometry.smoothed(points) : points)
            return tool == .pencil ? .pencil(path) : .highlighter(path)
        case .spotlight: return box { .spotlight($0) }
        case .blur: return box { .blur($0) }
        case .pixelate: return box { .pixelate($0) }
        default: return nil
        }
    }

    /// Whether a finished drag is worth keeping: a click without movement only marks with a stroke tool.
    public static func keeps(tool: MarkTool, start: CGPoint, end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) >= 2 || tool == .pencil || tool == .highlighter
    }
}

extension MarkGeometry {
    /// How dark a spotlight's surroundings go: black at this alpha.
    public static let spotlightDim: CGFloat = 0.55
}
