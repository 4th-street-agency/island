import SwiftUI
import IslandCore

/// The front permission prompt, in the island's card and at the top of the Agents page (Isaac 2026-12-21: "build the
/// agent approve and deny"). Each button answers the prompt it was drawn for, by id.
struct PermissionCardView: View {
    @ObservedObject var prompts: PermissionPrompts
    @ObservedObject var agents: AgentsFeature

    var body: some View {
        if let pending = prompts.queue.front {
            PermissionCardBody(
                pending: pending, title: agents.cardTitle(for: pending), counter: prompts.queue.counter,
                onReply: { reply in
                    prompts.answer(id: pending.id, reply)
                    prompts.onHandBack?()
                },
                onJump: {
                    agents.focus(sessionID: pending.session, app: pending.app)
                    prompts.onHandBack?()
                })
                // New buttons for each prompt, so a press begun on one prompt's button never ends on the next one's.
                .id(pending.id)
                .onAppear { prompts.cardAppeared() }
        }
    }
}

struct PermissionCardBody: View {
    let pending: PendingPermission
    let title: String
    let counter: String?
    let onReply: (PermissionReply) -> Void
    let onJump: () -> Void
    @Environment(\.narrowPage) private var narrow

    var body: some View {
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
            if !pending.summary.isEmpty {
                // Cut to fit, so the pointer and VoiceOver give all of it: nobody has to approve what they cannot read.
                Text(pending.summary)
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.8))
                    .lineLimit(narrow ? 3 : 1).truncationMode(.middle)
                    .padding(.top, 6)
                    .help(pending.summary)
                    .accessibilityLabel(pending.summary)
            }
            if narrow { narrowButtons.padding(.top, 10) } else {
                Spacer(minLength: 10)
                wideButtons
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Permission prompt, \(title), \(PermissionSummary.toolLabel(pending.tool)), \(pending.summary)")
    }

    /// One row. Jump becomes an icon when the four labels do not fit, so no label is ever cut.
    private var wideButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                replies
                Button("Jump", action: onJump).buttonStyle(PermissionButtonStyle())
            }
            HStack(spacing: 6) {
                replies
                Button(action: onJump) { Image(systemName: "arrow.up.forward.app") }
                    .buttonStyle(PermissionButtonStyle())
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
                Button("Jump", action: onJump).buttonStyle(PermissionButtonStyle(fills: true))
            }
        }
    }

    private var allow: some View {
        Button("Allow") { onReply(.allow) }.buttonStyle(PermissionButtonStyle(accent: true, fills: narrow))
    }

    private var allowSession: some View {
        Button("Allow for this session") { onReply(.allowSession) }.buttonStyle(PermissionButtonStyle(fills: narrow))
    }

    private var deny: some View {
        Button("Deny") { onReply(.deny) }.buttonStyle(PermissionButtonStyle(fills: narrow))
    }
}

/// `IslandButtonStyle` with a pink fill for Allow, and labels that never wrap or cut.
private struct PermissionButtonStyle: ButtonStyle {
    var accent = false
    /// Shares the row's width with its neighbours, in the narrow layout.
    var fills = false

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
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
    }
}
