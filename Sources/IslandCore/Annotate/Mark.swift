import CoreGraphics
import Foundation

/// A mark's colour, stored as RGBA so documents never depend on AppKit.
public struct MarkColor: Equatable, Hashable, Sendable, Codable {
    public var r: Double, g: Double, b: Double, a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let red = MarkColor(1, 0.231, 0.188)
    /// Red, orange, yellow, green, blue, purple, black, white (spec "The window").
    public static let palette: [MarkColor] = [
        .red, MarkColor(1, 0.584, 0), MarkColor(1, 0.8, 0), MarkColor(0.204, 0.78, 0.349),
        MarkColor(0, 0.478, 1), MarkColor(0.686, 0.322, 0.871), MarkColor(0, 0, 0), MarkColor(1, 1, 1),
    ]
}

public enum MarkWidth: Int, CaseIterable, Sendable, Codable {
    case thin, medium, thick

    public var stroke: CGFloat { [2, 4, 7][rawValue] }
    public var textSize: CGFloat { [14, 18, 26][rawValue] }
    public var counterDiameter: CGFloat { [18, 24, 32][rawValue] }
}

public enum ArrowStyle: String, CaseIterable, Sendable, Codable {
    case straight, ringed, curved, double

    public var symbol: String {
        switch self {
        case .straight: return "arrow.right"
        case .ringed: return "arrow.right.circle"
        case .curved: return "arrow.turn.up.right"
        case .double: return "arrow.left.and.right"
        }
    }
}

public enum TextStyle: String, CaseIterable, Sendable, Codable {
    case plain, bold, outlined, pill, softPill, shadow, mono

    public var title: String {
        switch self {
        case .plain: return "Plain"
        case .bold: return "Bold"
        case .outlined: return "Outlined"
        case .pill: return "Pill"
        case .softPill: return "Soft pill"
        case .shadow: return "Shadow"
        case .mono: return "Mono"
        }
    }

    /// Pill styles draw a rounded box behind the text, so their bounds grow by this padding on each side.
    public var padding: CGSize {
        self == .pill || self == .softPill ? CGSize(width: 8, height: 4) : .zero
    }
}

/// The last colour, width and styles used with a tool (spec "Marks"), kept across editors and launches
/// (Isaac 2026-10-07) as JSON in `annotate.styles`.
public struct MarkToolStyle: Equatable, Sendable, Codable {
    public var color: MarkColor
    public var width: MarkWidth
    public var arrow: ArrowStyle
    public var text: TextStyle

    public init(color: MarkColor = .red, width: MarkWidth = .medium, arrow: ArrowStyle = .straight,
                text: TextStyle = .pill) {
        self.color = color
        self.width = width
        self.arrow = arrow
        self.text = text
    }

    /// Keyed by the tool's raw value, so a tool added or removed later never breaks what is stored.
    public static func store(_ styles: [MarkTool: MarkToolStyle]) -> String {
        let keyed = Dictionary(uniqueKeysWithValues: styles.map { ($0.key.rawValue, $0.value) })
        guard let data = try? JSONEncoder().encode(keyed) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// What `store` wrote; empty for anything it cannot read.
    public static func restore(_ stored: String) -> [MarkTool: MarkToolStyle] {
        guard let keyed = try? JSONDecoder().decode([String: MarkToolStyle].self, from: Data(stored.utf8)) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: keyed.compactMap { key, style in
            MarkTool(rawValue: key).map { ($0, style) }
        })
    }
}

public enum MarkTool: String, CaseIterable, Sendable {
    case pointer, arrow, rectangle, filledRectangle, ellipse, line, pencil, highlighter, text, counter, spotlight,
         blur, pixelate, crop

    /// The toolbar, Select first (Isaac 2026-10-07), then the spec's order.
    public static let toolbar: [MarkTool] = allCases

    public var key: Character? {
        let keys: [MarkTool: Character] = [
            .pointer: "v", .arrow: "a", .rectangle: "r", .filledRectangle: "f", .ellipse: "o", .line: "l",
            .pencil: "p", .highlighter: "h", .text: "t", .counter: "n", .spotlight: "s", .blur: "b",
            .pixelate: "x", .crop: "c",
        ]
        return keys[self]
    }

    /// Whether picking this tool is remembered for the next editor (Isaac 2026-10-07). Crop is not: an editor should
    /// never open mid-crop.
    public var isRemembered: Bool { self != .crop }

    /// The tool a new editor opens on, from the stored raw value; Arrow when nothing usable is stored.
    public static func remembered(_ stored: String) -> MarkTool {
        guard let tool = MarkTool(rawValue: stored), tool.isRemembered else { return .arrow }
        return tool
    }

    public static func forKey(_ character: Character) -> MarkTool? {
        let lower = Character(character.lowercased())
        return allCases.first { $0.key == lower }
    }

    public var title: String {
        switch self {
        case .pointer: return "Select"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .filledRectangle: return "Filled rectangle"
        case .ellipse: return "Ellipse"
        case .line: return "Line"
        case .pencil: return "Pencil"
        case .highlighter: return "Highlighter"
        case .text: return "Text"
        case .counter: return "Counter"
        case .spotlight: return "Spotlight"
        case .blur: return "Blur"
        case .pixelate: return "Pixelate"
        case .crop: return "Crop"
        }
    }

    public var symbol: String {
        switch self {
        case .pointer: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .filledRectangle: return "rectangle.fill"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .pencil: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .counter: return "1.circle"
        case .spotlight: return "light.max"
        case .blur: return "drop.halffull"
        case .pixelate: return "squareshape.split.3x3"
        case .crop: return "crop"
        }
    }

    public var usesColor: Bool {
        ![.pointer, .spotlight, .blur, .pixelate, .crop].contains(self)
    }

    public var usesWidth: Bool { usesColor }
}

/// What a mark is and where, in the capture's points.
public enum MarkShape: Equatable, Sendable {
    /// `bend` is the curve's control point for a curved arrow, nil for the other styles.
    case arrow(start: CGPoint, end: CGPoint, bend: CGPoint?, style: ArrowStyle)
    case rectangle(CGRect, filled: Bool)
    case ellipse(CGRect)
    case line(start: CGPoint, end: CGPoint)
    case pencil([CGPoint])
    case highlighter([CGPoint])
    case text(origin: CGPoint, string: String, style: TextStyle)
    case counter(center: CGPoint, number: Int)
    case spotlight(CGRect)
    case blur(CGRect)
    case pixelate(CGRect)

    /// Spotlights, blurs and pixelates draw straight onto the image, under every other mark.
    public var drawsUnderMarks: Bool {
        switch self {
        case .spotlight, .blur, .pixelate: return true
        default: return false
        }
    }
}

public struct Mark: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var shape: MarkShape
    public var color: MarkColor
    public var width: MarkWidth

    public init(id: UUID = UUID(), shape: MarkShape, color: MarkColor, width: MarkWidth) {
        self.id = id
        self.shape = shape
        self.color = color
        self.width = width
    }

    public var counterNumber: Int? {
        if case .counter(_, let number) = shape { return number }
        return nil
    }
}

/// One capture's marks and crop, in the capture's points.
public struct MarkDocument: Equatable, Sendable {
    public static let minimumCrop: CGFloat = 8

    public let imageSize: CGSize
    public private(set) var marks: [Mark] = []
    public private(set) var crop: CGRect?

    public init(imageSize: CGSize) {
        self.imageSize = imageSize
    }

    /// The part of the image that is shown and saved.
    public var canvasRect: CGRect { crop ?? CGRect(origin: .zero, size: imageSize) }
    public var renderedSize: CGSize { canvasRect.size }

    public func mark(id: UUID) -> Mark? { marks.first { $0.id == id } }

    /// Appends `mark`; a counter gets the next number.
    public mutating func add(_ mark: Mark) {
        marks.append(mark)
        renumberCounters()
    }

    public mutating func replace(_ mark: Mark) {
        guard let index = marks.firstIndex(where: { $0.id == mark.id }) else { return }
        marks[index] = mark
        renumberCounters()
    }

    public mutating func remove(id: UUID) {
        marks.removeAll { $0.id == id }
        renumberCounters()
    }

    /// nil removes the crop. A crop is clamped to the image; under `minimumCrop` it is refused (false).
    @discardableResult
    public mutating func setCrop(_ rect: CGRect?) -> Bool {
        guard let rect else {
            crop = nil
            return true
        }
        let clamped = rect.standardized.intersection(CGRect(origin: .zero, size: imageSize))
        guard !clamped.isNull, clamped.width >= Self.minimumCrop, clamped.height >= Self.minimumCrop else { return false }
        crop = clamped
        return true
    }

    /// Spotlights, blurs and pixelates first (in creation order), then every other mark in creation order.
    public var drawOrder: [Mark] {
        marks.filter { $0.shape.drawsUnderMarks } + marks.filter { !$0.shape.drawsUnderMarks }
    }

    /// Counters read 1 to N in the order they were placed.
    private mutating func renumberCounters() {
        var next = 1
        for index in marks.indices {
            if case .counter(let center, _) = marks[index].shape {
                marks[index].shape = .counter(center: center, number: next)
                next += 1
            }
        }
    }
}
