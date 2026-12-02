import Foundation

public enum EdgeRailInput: Equatable, Sendable {
    /// The pointer rested on the hot zone for the hover delay; `buttonsDown` is a drag passing through.
    case dwelled(buttonsDown: Bool)
    case hovered(EdgeRailTool)
    case clicked(EdgeRailTool)
    /// The pointer left the rail and its card (the close delay has already run).
    case left
    case escape
    /// A hotkey or menu command: straight to that tool's card, from rest or from the open rail.
    case open(EdgeRailTool)
    /// A click on the resting tab: opens the rail on the tool nearest the pointer (the first when nil), as a dwell
    /// does; on a rail or card already open it changes nothing (controller ruling on Isaac's rail drag, 2026-11-11).
    case tabClicked(nearest: EdgeRailTool?)
    /// The tab was held 0.25 s and lifted: the rail and any card fold away at that moment (same ruling).
    case tabLifted
}

/// Rest, open and card state of the edge rail. Pure: the window controller feeds it inputs and draws the phase.
public struct EdgeRailState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case rest, open, card(EdgeRailTool)
    }

    public private(set) var phase: Phase = .rest
    /// The tool under the pointer (or the open card's tool). Kept when the rail closes, so the next open can reuse it.
    public private(set) var selected: EdgeRailTool?
    /// Tools shown, top to bottom (features switched off in Settings are left out). Setting it drops a selection or
    /// card that is no longer in it. A rail still open never keeps an empty selection: it falls back to the open
    /// card's tool, or on the bare rail to the first tool left.
    public var tools: [EdgeRailTool] {
        didSet {
            if let tool = selected, !tools.contains(tool) { selected = nil }
            if case .card(let tool) = phase, !tools.contains(tool) { phase = .rest }
            if phase == .open && tools.isEmpty { phase = .rest }
            guard selected == nil else { return }
            if case .card(let tool) = phase { selected = tool }
            if phase == .open { selected = tools.first }
        }
    }

    public var isOpen: Bool { phase != .rest }

    public init(tools: [EdgeRailTool]) {
        self.tools = tools
    }

    public mutating func handle(_ input: EdgeRailInput) {
        switch input {
        case .dwelled(let buttonsDown):
            // A drag passing the edge never opens the rail, and a rail with no tools has nothing to show.
            guard phase == .rest, !buttonsDown, let first = tools.first else { return }
            phase = .open
            selected = first
        case .hovered(let tool):
            guard isOpen, tools.contains(tool) else { return }
            // Hover in a card moves the selection only; the card stays until a click.
            selected = tool
        case .clicked(let tool):
            guard isOpen, tools.contains(tool) else { return }
            selected = tool
            phase = .card(tool)
        case .left, .escape, .tabLifted:
            phase = .rest
        case .tabClicked(let nearest):
            guard phase == .rest, let first = tools.first else { return }
            phase = .open
            selected = nearest.flatMap { tools.contains($0) ? $0 : nil } ?? first
        case .open(let tool):
            guard tools.contains(tool) else { return }
            selected = tool
            phase = .card(tool)
        }
    }
}
