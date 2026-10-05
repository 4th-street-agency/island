import CoreGraphics

public enum MarkKey: Equatable, Sendable {
    case escape, returnKey, delete
    case character(Character)
    case arrow(dx: Int, dy: Int, shift: Bool)
}

public struct MarkKeyState: Equatable, Sendable {
    public var editingText: Bool
    public var cropping: Bool
    public var hasSelection: Bool
    public var tool: MarkTool

    public init(editingText: Bool, cropping: Bool, hasSelection: Bool, tool: MarkTool) {
        self.editingText = editingText
        self.cropping = cropping
        self.hasSelection = hasSelection
        self.tool = tool
    }
}

public enum MarkKeyAction: Equatable, Sendable {
    case typeIntoText, endTextEditing, applyCrop, cancelCrop, clearSelection, pointerTool, close, done
    case chooseTool(MarkTool)
    case deleteSelection
    case nudge(dx: CGFloat, dy: CGFloat)
    case none
}

/// The editor's keys, in the spec's order of precedence: typing, then cropping, then everything else.
public enum MarkKeys {
    public static func action(for key: MarkKey, state: MarkKeyState) -> MarkKeyAction {
        if state.editingText {
            switch key {
            case .escape, .returnKey: return .endTextEditing
            default: return .typeIntoText
            }
        }
        if state.cropping {
            switch key {
            case .returnKey: return .applyCrop
            case .escape: return .cancelCrop
            default: return .none
            }
        }
        switch key {
        case .escape:
            if state.hasSelection { return .clearSelection }
            return state.tool == .pointer ? .close : .pointerTool
        case .returnKey:
            return .done
        case .delete:
            return state.hasSelection ? .deleteSelection : .none
        case .character(let character):
            return MarkTool.forKey(character).map { .chooseTool($0) } ?? .none
        case .arrow(let dx, let dy, let shift):
            guard state.hasSelection else { return .none }
            let step: CGFloat = shift ? 10 : 1
            return .nudge(dx: CGFloat(dx) * step, dy: CGFloat(dy) * step)
        }
    }
}
