import CoreGraphics

/// A button of the live markup ring.
public enum MarkupRingItem: Hashable, Sendable {
    case tool(MarkTool), color(Int), keep, clear

    /// The key that picks it, from the ring or while drawing; tools use the screenshot editor's.
    public var key: Character {
        switch self {
        case .tool(let tool): return tool.key ?? " "
        case .color(let index): return Character("\(index + 1)")
        case .keep: return "k"
        case .clear: return "c"
        }
    }

    /// The key as its button shows it.
    public var keyLabel: String { String(key).uppercased() }

    public var title: String {
        switch self {
        case .tool(let tool): return tool.title
        case .color(let index): return ["Red", "Yellow", "Green", "Blue"][index]
        case .keep: return "Keep"
        case .clear: return "Clear"
        }
    }
}

/// What a key press means to live markup.
public enum LiveMarkupKey: Equatable, Sendable {
    case choose(MarkupRingItem), escape, undo, ignore, passThrough
}

/// The tool ring at the pointer (Isaac 2026-12-21: the Apple Pencil "squeeze" menu as inspiration): its items, keys
/// and places. Screen points, y up.
public enum MarkupRing {
    public static let tools: [MarkTool] = [.pencil, .highlighter, .arrow, .rectangle, .ellipse, .spotlight]
    /// Red, yellow, green, blue.
    public static let colors: [MarkColor] = [0, 2, 3, 4].map { MarkColor.palette[$0] }
    /// Clockwise from the top.
    public static let items: [MarkupRingItem] =
        tools.map { .tool($0) } + colors.indices.map { .color($0) } + [.keep, .clear]

    public static let buttonSize: CGFloat = 44
    public static let gap: CGFloat = 6
    public static let minimumRadius: CGFloat = 70

    /// Wide enough that neighbouring buttons keep their gap.
    public static var radius: CGFloat {
        max(minimumRadius, ceil((buttonSize + gap) / (2 * sin(.pi / CGFloat(items.count)))))
    }

    /// From the centre to the ring's outer edge.
    public static var extent: CGFloat { radius + buttonSize / 2 }

    /// Where button `index` sits from the centre.
    public static func offset(of index: Int) -> CGVector {
        let angle = CGFloat.pi / 2 - 2 * .pi * CGFloat(index) / CGFloat(items.count)
        return CGVector(dx: radius * cos(angle), dy: radius * sin(angle))
    }

    /// The pointer, moved in far enough that the whole ring is inside `visibleFrame` (the recorded display's).
    public static func center(pointer: CGPoint, visibleFrame: CGRect) -> CGPoint {
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            high - low >= 2 * extent ? min(max(value, low + extent), high - extent) : (low + high) / 2
        }
        return CGPoint(x: clamp(pointer.x, visibleFrame.minX, visibleFrame.maxX),
                       y: clamp(pointer.y, visibleFrame.minY, visibleFrame.maxY))
    }

    /// Not `MarkTool.forKey`: there C is Crop, here it is Clear.
    public static func item(forKey character: Character) -> MarkupRingItem? {
        let key = Character(character.lowercased())
        if let other = items.first(where: { item in
            if case .tool = item { return false }
            return item.key == key
        }) { return other }
        return tools.first { $0.key == key }.map { .tool($0) }
    }

    /// `characters` is `charactersIgnoringModifiers`, which leaves Shift in; `unshifted` is the key without it, for
    /// Shift is held to square a shape. The ring's keys work with the ring closed too, while drawing (Isaac 2026-12-28:
    /// "keyboard shortcuts for the markup tools"); idle, no key is live markup's. Anything with ⌘, ⌃ or ⌥ is left
    /// alone, except ⌘Z. A held key picks once: a held K would flicker Keep on and off.
    public static func keyAction(characters: String, unshifted: String, isEscape: Bool, command: Bool,
                                 control: Bool, option: Bool, shift: Bool, isRepeat: Bool,
                                 mode: LiveMarkupMode) -> LiveMarkupKey {
        guard mode != .idle else { return .passThrough }
        let modified = command || control || option
        if isEscape { return modified ? .passThrough : .escape }
        if command, !control, !option, !shift, characters.lowercased() == "z" { return .undo }
        if modified { return .passThrough }
        guard !isRepeat, let item = item(typed: characters) ?? item(typed: unshifted) else { return .ignore }
        return .choose(item)
    }

    private static func item(typed: String) -> MarkupRingItem? {
        typed.count == 1 ? typed.first.flatMap { item(forKey: $0) } : nil
    }
}
