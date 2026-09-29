import SwiftUI
import IslandCore

struct AgentsPage: View {
    @ObservedObject var agents: AgentsFeature

    var body: some View {
        VStack(spacing: 8) {
            if agents.sessions.isEmpty {
                EmptyPanelState(
                    symbol: "sparkles", title: "No agents running",
                    detail: agents.hookInstalled || agents.cursorHookInstalled
                        ? "Start Claude Code, Codex or Cursor and sessions show up here."
                        : "Connect Claude Code or Cursor to hear the moment a session needs you.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(agents.sessions) { session in
                            AgentRow(session: session) { agents.focus(session) }
                        }
                    }
                }
            }
            if let error = agents.lastError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
            }
            // The connect buttons share the footer's height when they fit beside it (the panel is short), and
            // drop onto their own line when both are showing.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) {
                    UsageFooter(claudeToday: agents.claudeToday, claude: agents.claudeLimits, codex: agents.codexLimits)
                    Spacer(minLength: 0)
                    connectButtons
                }
                VStack(spacing: 8) {
                    connectButtons
                    UsageFooter(claudeToday: agents.claudeToday, claude: agents.claudeLimits, codex: agents.codexLimits)
                }
            }
        }
    }

    /// One compact line of buttons, at most one per hook that is not yet connected.
    @ViewBuilder
    private var connectButtons: some View {
        if !agents.hookInstalled || !agents.cursorHookInstalled {
            HStack(spacing: 8) {
                if !agents.hookInstalled {
                    Button("Connect Claude Code") { agents.connectClaude() }.buttonStyle(IslandButtonStyle())
                }
                if !agents.cursorHookInstalled {
                    Button("Connect Cursor") { agents.connectCursor() }.buttonStyle(IslandButtonStyle())
                }
            }
        }
    }
}

struct AgentRow: View {
    let session: AgentSession
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                StateDot(state: session.state)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(detail)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(badge)
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.08)))
                Text(session.updatedAt, style: .relative)
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                    .frame(width: 84, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white.opacity(session.state.isWaiting ? 0.1 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.islandPink.opacity(session.state.isWaiting ? 0.6 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }

    private var detail: String {
        switch session.state {
        case .working: return "Working"
        case .waiting(let message): return message
        case .idle: return "Idle"
        case .finished: return session.message ?? "Done"
        }
    }

    private var badge: String {
        switch session.source {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        }
    }
}

struct StateDot: View {
    let state: AgentSession.State

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: state != .working)) { context in
            let pulse = state == .working ? 0.55 + 0.45 * sin(context.date.timeIntervalSinceReferenceDate * 3) : 1
            Circle().fill(color).frame(width: 7, height: 7).opacity(pulse)
        }
    }

    private var color: Color {
        switch state {
        case .waiting: return .islandPink
        case .working: return .islandGreen
        case .idle, .finished: return .white.opacity(0.35)
        }
    }
}

struct UsageFooter: View {
    let claudeToday: TokenTally
    let claude: ClaudeRateLimits?
    let codex: CodexRateLimits?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text("Claude").frame(width: 42, alignment: .leading)
                if let claude, !claude.isEmpty {
                    if let window = claude.fiveHour {
                        LimitMeter(label: "5h", used: window.usedPercent, resetsAt: window.resetsAt, resetStyle: .time)
                    }
                    if let window = claude.sevenDay {
                        LimitMeter(label: "Week", used: window.usedPercent, resetsAt: window.resetsAt, resetStyle: .weekday)
                    }
                } else {
                    Text("\(TokenText.short(claudeToday.billable)) tokens today")
                }
                Spacer(minLength: 0)
            }
            if let codex, codex.primary != nil || codex.secondary != nil {
                HStack(spacing: 12) {
                    Text("Codex").frame(width: 42, alignment: .leading)
                    if let window = codex.primary {
                        LimitMeter(label: "5h", used: window.usedPercent, resetsAt: window.resetsAt, resetStyle: .time)
                    }
                    if let window = codex.secondary {
                        LimitMeter(label: "Week", used: window.usedPercent, resetsAt: window.resetsAt, resetStyle: .weekday)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.6))
        .lineLimit(1)
    }
}

struct LimitMeter: View {
    enum ResetStyle { case time, weekday }
    let label: String
    let used: Double
    let resetsAt: Date
    let resetStyle: ResetStyle

    var body: some View {
        let isReset = resetsAt < Date()
        let shown = isReset ? 0 : used
        HStack(spacing: 5) {
            Text(label)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(color(shown)).frame(width: 36 * min(1, shown / 100))
            }
            .frame(width: 36, height: 4)
            Text("\(Int(shown.rounded()))%").monospacedDigit()
            if !isReset {
                Text(resetStyle == .time ? resetsAt.formatted(date: .omitted, time: .shortened)
                                         : resetsAt.formatted(.dateTime.weekday(.abbreviated)))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
    }

    private func color(_ used: Double) -> Color {
        used >= 90 ? .red : used >= 70 ? .orange : .islandGreen
    }
}
