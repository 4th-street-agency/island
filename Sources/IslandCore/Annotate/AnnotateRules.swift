import CoreGraphics
import Foundation

extension MarkGeometry {
    /// The part of a blur or pixelate box on the image: the pixels it uses and the area it covers. nil when none of it
    /// is on the image (final review I-1: past the edge the effect was stretched over the whole box).
    public static func effectRect(_ rect: CGRect, imageSize: CGSize) -> CGRect? {
        let clipped = rect.standardized.intersection(CGRect(origin: .zero, size: imageSize))
        return clipped.isNull || clipped.isEmpty ? nil : clipped
    }
}

/// A text mark's lines, for sizing the field it is typed in.
public enum MarkText {
    /// Lines as typed: a new line at the end starts an empty line, which the field must show.
    public static func lineCount(_ string: String) -> Int {
        string.replacingOccurrences(of: "\r\n", with: "\n").reduce(1) { $1 == "\n" || $1 == "\r" ? $0 + 1 : $0 }
    }
}

/// Where Done writes (final review I-3). Only Island's own PNG copies are overwritten; a macOS screenshot the tray only
/// points at, or an image that is not a PNG, gets a new tray copy, so the original is never changed.
public enum AnnotateSave: Equatable, Sendable {
    case skip
    case overwrite
    case newCopy(name: String)

    public static func target(for item: TrayItem, hasChanges: Bool) -> AnnotateSave {
        guard hasChanges else { return .skip }
        let isPNG = (item.name as NSString).pathExtension.lowercased() == "png"
        if item.referencePath == nil, item.storedPath != nil, isPNG { return .overwrite }
        return .newCopy(name: "\((item.name as NSString).deletingPathExtension) edited.png")
    }
}

/// What a mouse press on the canvas does (final review I-4: the selected mark moves whatever the tool).
public enum MarkPress: Equatable, Sendable {
    case move(UUID)
    /// A double-click on a mark: edit it when it is a text, else select and move it.
    case editOrMove(UUID)
    case deselect
    /// The active tool draws (or places a text or a counter).
    case draw

    /// The mark a move selects: the one under the pointer, else the press's own.
    public static func selected(from hit: UUID?, fallback: UUID) -> UUID { hit ?? fallback }

    public static func action(tool: MarkTool, selection: UUID?, hit: UUID?, clickCount: Int) -> MarkPress {
        if clickCount >= 2, let hit { return .editOrMove(hit) }
        if tool == .pointer { return hit.map { .move($0) } ?? .deselect }
        // Any tool but crop grabs the mark under the pointer (Isaac 2026-10-07); empty space draws.
        if tool != .crop, let hit { return .move(hit) }
        return .draw
    }
}
