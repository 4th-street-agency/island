import SwiftUI
import IslandCore

/// The Settings window's spacing (redesign 2026-10-01, spec 4.6): roomy pages, rows at least 36 pt tall.
enum SettingsLayout {
    /// 200 pt plus the few points "Volume and brightness" needs to show whole.
    static let sidebarWidth: CGFloat = 208
    static let sidePadding: CGFloat = 28
    static let groupSpacing: CGFloat = 24
    static let rowMinHeight: CGFloat = 36
    static let rowInset: CGFloat = 12
    static let previewHeight: CGFloat = 160
    static let window = CGSize(width: 780, height: 580)
    static let minWindow = CGSize(width: 720, height: 520)
}

extension EnvironmentValues {
    /// True while the Settings window is on screen and not covered: the previews animate only then.
    @Entry var settingsAnimates = false
    /// The island's current metrics, so the previews draw it as it is on screen (notch style on a notched screen).
    @Entry var settingsMetrics = IslandMetrics(menuBarHeight: 30)
}

/// A page's icon: its symbol in white on a rounded square of its tint, as System Settings draws them.
struct SettingsIcon: View {
    let page: SettingsPage
    var size: CGFloat = 22

    var body: some View {
        let tint = Color(hex: page.tintHex) ?? .gray
        Image(systemName: page.symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Every page: the header (icon, title, one sentence), an optional live preview, then its groups.
struct SettingsPageView<Preview: View, Content: View>: View {
    let page: SettingsPage
    @ViewBuilder var preview: Preview
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
                header
                preview
                content
            }
            .padding(.horizontal, SettingsLayout.sidePadding)
            .padding(.top, 20)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            SettingsIcon(page: page, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title).font(.system(size: 20, weight: .semibold))
                if !page.summary.isEmpty {
                    Text(page.summary).font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension SettingsPageView where Preview == EmptyView {
    init(page: SettingsPage, @ViewBuilder content: () -> Content) {
        self.page = page
        self.preview = EmptyView()
        self.content = content()
    }
}

/// A titled group of rows on one rounded background, with hairlines between rows. Rows that are not there (an `if`
/// that is false) leave no divider behind.
struct SettingsGroup<Content: View>: View {
    var title: String? = nil
    /// A note under the group's box, the way System Settings explains a group.
    var caption: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 2)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider().padding(.horizontal, SettingsLayout.rowInset) }
                        row
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            if let caption {
                Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
    }
}

/// One row: the title on the left, its control on the right, and the caption that explains it underneath.
struct SettingsRow<Accessory: View>: View {
    let title: String
    var caption: String? = nil
    /// A colour dot before the title (a calendar's colour).
    var dot: Color? = nil
    @ViewBuilder var accessory: Accessory
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                if let dot { Circle().fill(dot).frame(width: 9, height: 9).padding(.trailing, -4) }
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(isEnabled ? .primary : .tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                accessory
            }
            .frame(minHeight: 20)
            if let caption {
                SettingsCaption(text: caption).padding(.trailing, 4)
            }
        }
        .padding(.horizontal, SettingsLayout.rowInset)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: SettingsLayout.rowMinHeight, alignment: .leading)
    }
}

struct SettingsCaption: View {
    let text: String
    var color: Color? = nil
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(isEnabled ? .secondary : .tertiary))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A switch row.
struct ToggleRow: View {
    let title: String
    var caption: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, caption: caption) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A slider with no value text, for settings that are felt rather than read.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        SettingsRow(title: title) {
            Slider(value: $value, in: range) { Text(title) }
                .labelsHidden().controlSize(.small).frame(width: 180)
        }
    }
}

/// A value with small up and down arrows beside it.
struct StepperRow<Value: Strideable & Comparable>: View where Value.Stride: SignedNumeric {
    let title: String
    var caption: String? = nil
    let value: String
    @Binding var number: Value
    let range: ClosedRange<Value>
    var step: Value.Stride = 1

    var body: some View {
        SettingsRow(title: title, caption: caption) {
            HStack(spacing: 6) {
                Text(value).font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                Stepper(title, value: $number, in: range, step: step).labelsHidden().controlSize(.small)
            }
        }
    }
}

/// A pop up menu row.
struct PickerRow<Selection: Hashable, Options: View>: View {
    let title: String
    var caption: String? = nil
    @Binding var selection: Selection
    @ViewBuilder var options: Options

    var body: some View {
        SettingsRow(title: title, caption: caption) {
            Picker(selection: $selection) { options } label: { EmptyView() }
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityLabel(title)
        }
    }
}

/// A segmented control row: a few short choices side by side.
struct SegmentedRow<Selection: Hashable, Options: View>: View {
    let title: String
    var caption: String? = nil
    @Binding var selection: Selection
    @ViewBuilder var options: Options

    var body: some View {
        SettingsRow(title: title, caption: caption) {
            Picker(selection: $selection) { options } label: { EmptyView() }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(title)
        }
    }
}

/// The dark stage every live preview sits on: rounded 12, the island's own black world in both appearances.
/// Previews never take input and never touch the real island.
struct PreviewCard<Content: View>: View {
    var height: CGFloat = SettingsLayout.previewHeight
    let label: String
    /// What the preview is showing right now, in a line at the bottom ("When the track changes").
    var caption: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2B2F3A") ?? .gray, Color(hex: "#15171C") ?? .black],
                           startPoint: .top, endPoint: .bottom)
            content
            if let caption {
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: caption)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}
