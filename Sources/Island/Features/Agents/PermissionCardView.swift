import SwiftUI
import IslandCore

/// The front permission prompt, in the island's card and at the top of the Agents page (Isaac 2026-12-21: "build the
/// agent approve and deny"). Each button answers the prompt it was drawn for, by id.
struct PermissionCardView: View {
    @ObservedObject var prompts: PermissionPrompts
    @ObservedObject var agents: AgentsFeature
    /// On the open panel, whose height is fixed: the text gives up a line or two when the whole prompt does not fit. What
    /// "Allow for this session" would add never gives up any.
    var tightens = false
    /// Around the content, as part of the card: a click there counts as one on the card.
    var padding: CGFloat
    @Environment(\.islandWindow) private var window

    var body: some View {
        if let pending = prompts.queue.front {
            Group {
                if tightens {
                    ViewThatFits(in: .vertical) {
                        ForEach([3, 2, 1], id: \.self) { lines in
                            card(pending, lines: lines).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    card(pending, lines: 3)
                }
            }
                .padding(padding)
                // The one click that turns Y, S and N on. The buttons take their own clicks (Isaac 2026-12-28, "option a").
                .contentShape(Rectangle())
                .gesture(TapGesture().onEnded { prompts.cardClicked(id: pending.id, in: window) })
                // New for each prompt, so a press begun on one prompt's card or button never ends on the next one's.
                .id(pending.id)
                .onAppear { prompts.cardAppeared() }
        }
    }

    private func card(_ pending: PendingPermission, lines: Int) -> some View {
        PermissionCardBody(
            pending: pending, title: agents.cardTitle(for: pending), counter: prompts.queue.counter, lines: lines,
            showsKeys: window.map { prompts.arming.isArmed($0, for: pending) } ?? false,
            onReply: { reply in
                prompts.answer(id: pending.id, reply)
                KeyboardHandBack.now()
            },
            onJump: { agents.focus(sessionID: pending.session, app: pending.app) })
    }
}

extension PermissionCardBody {
    /// Around the content in the island's card.
    static let islandPadding: CGFloat = 14

    /// The height the island's card needs for `pending` at this width, measured from the view itself, so the text, the
    /// notes and the buttons always fit (`IslandMetrics.cardContentHeight`). The title and the counter never change it.
    @MainActor static func islandHeight(for pending: PendingPermission, width: CGFloat) -> CGFloat {
        let view = PermissionCardBody(pending: pending, title: "Island", counter: nil, onReply: { _ in }, onJump: {})
            .frame(width: width - 2 * islandPadding)
            .fixedSize(horizontal: false, vertical: true)
        return NSHostingView(rootView: view).fittingSize.height + 2 * islandPadding
    }
}

struct PermissionCardBody: View {
    let pending: PendingPermission
    let title: String
    let counter: String?
    /// The most lines of the text. With one, the gaps are smaller too.
    var lines = 3
    /// Y, S and N answer now: each shows on its button.
    var showsKeys = false
    let onReply: (PermissionReply) -> Void
    let onJump: () -> Void
    @Environment(\.narrowPage) private var narrow

    var body: some View {
        // Drawn, in the tooltip and read out: always the same text in the same order.
        let title = PermissionSummary.leftToRight(title), whole = PermissionSummary.leftToRight(pending.summary)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.islandPink)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(PermissionSummary.toolLabel(pending.tool))
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.08)))
                Spacer(minLength: 0)
                if let counter {
                    Text(counter).font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55)).fixedSize()
                }
            }
            let summary = PermissionSummary.parts(of: pending.summary)
            if !summary.text.isEmpty {
                // Longer text is cut to fit, so the pointer and VoiceOver give all of it: nobody has to approve
                // what they cannot read.
                Text(PermissionSummary.leftToRight(summary.text))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.8))
                    .lineLimit(lines).truncationMode(.middle)
                    .padding(.top, lines == 1 ? 3 : 6)
                    .help(whole)
                    .accessibilityLabel(whole)
            }
            // Not even the pointer has the rest, so this stands apart, where the fitting cannot hide it.
            if summary.isCut {
                note("Cut, see Claude Code for all of it", color: .orange).help(whole)
            } else if pending.emptiesFile {
                note("Leaves the file empty", color: .orange)
            } else if pending.leavesOut {
                note("Details in Claude Code", color: .white.opacity(0.55))
            }
            if pending.canAllowSession, let grant {
                // Never cut: `PermissionDecision.maxGrantLength` keeps it short enough for every surface.
                Text(verbatim: "This session: \(grant)")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, lines == 1 ? 2 : 4)
                    .accessibilityLabel("This session: \(grant)")
            }
            if narrow { narrowButtons.padding(.top, 10) } else {
                Spacer(minLength: lines == 1 ? 6 : 10)
                wideButtons
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Permission prompt, \(title), \(PermissionSummary.toolLabel(pending.tool)), \(whole)")
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).lineLimit(1).padding(.top, 3)
    }

    /// One row. Jump becomes an icon when the four labels do not fit, so no label is ever cut.
    private var wideButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                replies
                Button("Jump", action: onJump).buttonStyle(style())
            }
            HStack(spacing: 6) {
                replies
                Button(action: onJump) { Image(systemName: "arrow.up.forward.app") }
                    .buttonStyle(style())
                    .help("Jump")
                    .accessibilityLabel("Jump")
            }
        }
    }

    @ViewBuilder private var replies: some View {
        allow
        if pending.canAllowSession { allowSession }
        deny
    }

    /// The edge rail's 272 pt page: four labels never fit one row there.
    private var narrowButtons: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                allow
                deny
            }
            HStack(spacing: 6) {
                if pending.canAllowSession { allowSession }
                Button("Jump", action: onJump).buttonStyle(style())
            }
        }
    }

    private var allow: some View {
        Button("Allow") { onReply(.allow) }.buttonStyle(style("Y", accent: true))
    }

    private var allowSession: some View {
        Button("Allow for this session") { onReply(.allowSession) }.buttonStyle(style("S"))
            .help(grant ?? "")
            .accessibilityLabel("Allow for this session, \(grant ?? "")")
    }

    private var grant: String? { pending.sessionGrant.map(PermissionSummary.leftToRight) }

    private func style(_ key: String? = nil, accent: Bool = false) -> PermissionButtonStyle {
        PermissionButtonStyle(accent: accent, fills: narrow, key: showsKeys ? key : nil)
    }

    private var deny: some View {
        Button("Deny") { onReply(.deny) }.buttonStyle(style("N"))
    }
}

/// `IslandButtonStyle` with a pink fill for Allow, and labels that never wrap or cut.
private struct PermissionButtonStyle: ButtonStyle {
    var accent = false
    /// Shares the row's width with its neighbours, in the narrow layout.
    var fills = false
    /// The key that presses it, on its corner, so it never moves or widens anything.
    var key: String?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(accent ? .black : .white)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: 24)
            .background(Capsule().fill(accent ? Color.islandPink.opacity(configuration.isPressed ? 0.75 : 1)
                                              : .white.opacity(configuration.isPressed ? 0.24 : 0.14)))
            .overlay(alignment: .topTrailing) {
                if let key {
                    Text(key).font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 12, height: 12)
                        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white))
                        .offset(x: 2, y: -4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
    }
}
