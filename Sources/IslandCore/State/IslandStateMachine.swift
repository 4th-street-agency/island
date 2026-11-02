import Foundation

public enum IslandInput: Equatable, Sendable {
    case click, pointerEntered, pointerExited, swipeDown, swipeUp, escape
    case selectTab(PanelTab)
    case dragStarted, dragEnded
    /// A click on the child circle: opens the panel on that activity's page (its click tab).
    case clickChild(ActivityKind)
}

/// Open, hover and drag state. Pure: the app feeds it inputs and asks it which shape to draw.
public struct IslandStateMachine: Equatable, Sendable {
    public private(set) var isExpanded = false
    public private(set) var isHovering = false
    public private(set) var isDragging = false
    public private(set) var selectedTab: PanelTab = .media
    public var expandOnHover: Bool
    /// Set by the app while the tray has a selection: the pointer leaving does not close the panel.
    public var holdsOpen = false
    /// Tabs of features switched off in Settings (`FeatureSwitch`): never selected, and the selected tab moves off one.
    public var hiddenTabs: Set<PanelTab> = [] {
        didSet { if hiddenTabs.contains(selectedTab), let tab = firstVisibleTab { selectedTab = tab } }
    }

    public init(expandOnHover: Bool = false) {
        self.expandOnHover = expandOnHover
    }

    public mutating func handle(_ input: IslandInput, primary: LiveActivity?) {
        switch input {
        case .click:
            // The capture card's buttons take its clicks; a click on its body opens nothing.
            if primary?.presentation == .card && !isExpanded { return }
            if isExpanded { isExpanded = false } else { open(for: primary) }
        case .pointerEntered:
            isHovering = true
            // A drag over the island keeps the drop zone up (Isaac 2026-10-06): hover never opens the panel mid-drag.
            // Nor over a pill whose click does its own thing, or that click could never land (stress test 2026-10-30).
            if expandOnHover && !isExpanded && !isDragging && primary?.presentation != .card
                && primary?.clickActionable != true { open(for: primary) }
        case .pointerExited:
            isHovering = false
            if isExpanded && !isDragging && !holdsOpen { isExpanded = false }
        case .swipeDown:
            if !isExpanded { open(for: primary) }
        case .swipeUp, .escape:
            isExpanded = false
        case .selectTab(let tab):
            if !hiddenTabs.contains(tab) { selectedTab = tab }
        case .dragStarted:
            isDragging = true
            // An open panel stays open while dragging, and the Tray tab's halves become the drop targets.
            if isExpanded && !hiddenTabs.contains(.tray) { selectedTab = .tray }
        case .dragEnded:
            isDragging = false
        case .clickChild(let kind):
            guard !isExpanded else { return }
            if let tab = kind.clickTab, !hiddenTabs.contains(tab) { selectedTab = tab }
            isExpanded = true
        }
    }

    /// What an island on a display the pointer is not using follows (all displays, 2026-11-02): the same drag, never
    /// open and never hovered, so it draws the collapsed form of the same primary with its child circle.
    public var passive: IslandStateMachine {
        var copy = self
        copy.isExpanded = false
        copy.isHovering = false
        copy.holdsOpen = false
        return copy
    }

    /// The tab bar's first visible tab, else any visible tab (Timer, Breaks).
    private var firstVisibleTab: PanelTab? {
        (PanelTab.tabBarCases + PanelTab.allCases).first { !hiddenTabs.contains($0) }
    }

    /// The child circle shows only beside a collapsed island: never with the panel open or the drop zone up.
    public func child(_ candidate: LiveActivity?) -> LiveActivity? {
        isExpanded || isDragging ? nil : candidate
    }

    public func shapeKind(primary: LiveActivity?) -> IslandShapeKind {
        if isExpanded { return .expanded }
        if isDragging { return .dropZone }
        return primary?.shapeKind ?? .idle
    }

    /// Every way of opening (click, hover, swipe down) opens on the live activity's own page, else the last tab
    /// (Isaac 2026-10-02).
    private mutating func open(for primary: LiveActivity?) {
        if let tab = primary?.kind.clickTab, !hiddenTabs.contains(tab) { selectedTab = tab }
        isExpanded = true
    }
}
