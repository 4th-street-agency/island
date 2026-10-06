import SwiftUI
import AppKit
import IslandCore

struct HeaderIcon: View {
    let symbol: String
    var active = false
    /// The page this icon opens is showing: the same capsule the left tab icons get.
    var selected = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(active ? (Color(hex: "#FFD60A") ?? .yellow) : .white.opacity(selected ? 1 : 0.6))
            .frame(width: 26, height: 22)
            // 30 x 22 like the tab capsules, drawn past the icon's own 26 pt frame so the layout does not move.
            .background { Capsule().fill(.white.opacity(selected ? 0.14 : 0)).frame(width: 30, height: 22) }
            .contentShape(Rectangle())
    }
}

struct UtilityControls: View {
    @ObservedObject var model: AppModel
    @ObservedObject var utilities: UtilitiesFeature

    init(model: AppModel) {
        self.model = model
        self.utilities = model.utilities
    }

    var body: some View {
        HStack(spacing: 2) {
            // Each icon goes with its feature's switch in Settings > General > Features.
            if model.enabledFeatures.contains(.timer) {
                MenuIconButton(symbol: IslandSymbols.keepAwake(on: utilities.keepAwakeOn),
                               active: utilities.keepAwakeOn, help: "Keep this Mac awake") {
                    if utilities.keepAwakeOn {
                        return [.item("Stop keeping awake") { utilities.stopKeepAwake() }]
                    }
                    return KeepAwakeDuration.allCases.map { duration in .item(duration.title) { utilities.keepAwake(duration) } }
                }
            }
            // The Breaks page has no tab icon on the left; this opens it, and stays lit while it shows.
            if model.enabledFeatures.contains(.breaks) {
                Button {
                    withAnimation(IslandMotion.contentIn.animation) { model.send(.selectTab(.breaks)) }
                } label: {
                    HeaderIcon(symbol: IslandSymbols.screenBreak, selected: model.machine.selectedTab == .breaks)
                }
                .buttonStyle(PressScaleStyle())
                .help("Screen breaks")
            }
            // A plain button that opens the Timer tab. The menu it replaced moved to the tab itself.
            if model.enabledFeatures.contains(.timer) {
                Button {
                    withAnimation(IslandMotion.contentIn.animation) { model.send(.selectTab(.timer)) }
                } label: {
                    HeaderIcon(symbol: "timer", active: utilities.timer != nil, selected: model.machine.selectedTab == .timer)
                }
                .buttonStyle(PressScaleStyle())
                .help("Timer")
            }
        }
    }
}

/// One row of a menu opened by `MenuIconButton`.
enum MenuEntry {
    case item(String, () -> Void)
    case separator
}

/// A header icon that opens a menu. It is a plain SwiftUI button that pops an NSMenu on click, instead of a
/// SwiftUI `Menu`: that one is drawn by an embedded AppKit control, which AppKit re-snaps to whole pixels after
/// the panel's open spring settles, so the icon jumped about a point on its own.
struct MenuIconButton: View {
    let symbol: String
    var active = false
    let help: String
    let entries: () -> [MenuEntry]

    var body: some View {
        Button {
            let menu = NSMenu()
            for entry in entries() {
                switch entry {
                case .item(let title, let action): menu.addItem(ClosureMenuItem(title: title, action: action))
                case .separator: menu.addItem(.separator())
                }
            }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        } label: {
            HeaderIcon(symbol: symbol, active: active)
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, action handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func fire() { handler() }
}
