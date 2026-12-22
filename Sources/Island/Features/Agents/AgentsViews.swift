import SwiftUI
import IslandCore

struct AgentsPage: View {
    @ObservedObject var agents: AgentsFeature
    @ObservedObject private var prompts: PermissionPrompts
    @Environment(\.narrowPage) private var narrow

    init(agents: AgentsFeature) {
        self.agents = agents
        prompts = agents.prompts
    }

    /// A waiting prompt leads the page, so the panel and the edge rail's card can answer it too (Isaac 2026-12-22:
    /// "build both with the menu bar change"). Until it is answered the usage and the connect buttons give their room to
    /// the sessions, and the rail's card grows (`EdgeRailCard.height`).
    var body: some View {
        let prompting = prompts.queue.front != nil
        VStack(spacing: 8) {
            if prompting {
                PermissionCardView(prompts: prompts, agents: agents, tightens: !narrow)
                    .fixedSize(horizontal: false, vertical: narrow)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.islandPink.opacity(0.6), lineWidth: 1))
                    .layoutPriority(1)
            }
            if agents.sessions.isEmpty, prompting {
                Spacer(minLength: 0)
            } else if agents.sessions.isEmpty {
                EmptyPanelState(
                    symbol: "sparkles", title: "No agents running",
                    detail: agents.hookInstalled || agents.cursorHookInstalled
                        ? "Start Claude Code, Codex or Cursor and sessions show up here."
                        : "Connect Claude Code or Cursor to hear the moment a session needs you.")
            } else if prompting {
                // A long prompt can leave less than a row: then none, rather than a sliver of one.
                ViewThatFits(in: .vertical) {
                    sessionList.frame(minHeight: 40, idealHeight: 40, maxHeight: .infinity)
                    Color.clear
                }
            } else {
                sessionList
            }
            if let error = agents.lastError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
            }
            if !prompting { footer }
        }
    }

    private var sessionList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(agents.sessions) { session in
                    AgentRow(session: session) { agents.focus(session) }
                }
            }
        }
    }

    /// The connect buttons share the footer's height when they fit beside it (the panel is short), and drop onto their
    /// own line when both are showing.
    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 12) {
                UsageFooter(claudeToday: agents.claudeToday, claude: agents.claudeLimits, codex: agents.codexLimits,
                            antigravity: agents.antigravity, grokBot: agents.grokBot)
                Spacer(minLength: 0)
                connectButtons
            }
            VStack(spacing: 8) {
                connectButtons
                UsageFooter(claudeToday: agents.claudeToday, claude: agents.claudeLimits, codex: agents.codexLimits,
                            antigravity: agents.antigravity, grokBot: agents.grokBot)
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
    @Environment(\.narrowPage) private var narrow

    var body: some View {
        Button(action: onTap) {
            Group {
                if narrow { narrowLayout } else { wideLayout }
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

    private var wideLayout: some View {
        HStack(spacing: 10) {
            StateDot(state: session.state)
            VStack(alignment: .leading, spacing: 1) {
                titleText
                detailText.lineLimit(1)
            }
            Spacer(minLength: 8)
            badgeText
            timeText.frame(width: 84, alignment: .trailing)
        }
    }

    /// The edge rail's card: one line beside the dot left about ten characters for the title and the message, so the
    /// source and the time move under them and a waiting message may take two lines (stress test 2026-11-11).
    private var narrowLayout: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StateDot(state: session.state)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 1) {
                titleText
                detailText.lineLimit(2)
                HStack(spacing: 6) {
                    badgeText
                    timeText
                }
                .padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
    }

    private var titleText: some View {
        Text(session.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
    }

    private var detailText: some View {
        Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
    }

    private var badgeText: some View {
        Text(badge)
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(.white.opacity(0.08)))
    }

    private var timeText: some View {
        Text(session.updatedAt, style: .relative)
            .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
            .lineLimit(1)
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
    var antigravity: AntigravityQuota? = nil
    var grokBot: GrokBotUsage? = nil
    @Environment(\.narrowPage) private var narrow

    /// One row per source, the names in a column as wide as the longest (2026-12-09: "Claude/GPT" no longer fit the
    /// old 42 pt column).
    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("Claude")
                if let claude, !claude.isEmpty {
                    meters {
                        if let window = claude.fiveHour { fiveHour(window.usedPercent, window.resetsAt) }
                        if let window = claude.sevenDay { week(window.usedPercent, window.resetsAt) }
                    }
                } else {
                    Text("\(TokenText.short(claudeToday.billable)) tokens today")
                }
            }
            if let codex, codex.primary != nil || codex.secondary != nil {
                GridRow {
                    Text("Codex")
                    meters {
                        if let window = codex.primary { fiveHour(window.usedPercent, window.resetsAt) }
                        if let window = codex.secondary { week(window.usedPercent, window.resetsAt) }
                    }
                }
            }
            ForEach(antigravityGroups, id: \.name) { group in
                GridRow {
                    Text(group.shortLabel)
                    meters {
                        if let window = group.fiveHour { fiveHour(window.usedPercent, window.resetsAt) }
                        if let window = group.weekly { week(window.usedPercent, window.resetsAt) }
                    }
                }
            }
            if let grokBot {
                GridRow {
                    Text("Grok")
                    meters { week(grokBot.usedPercent, grokBot.resetsAt) }
                }
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.6))
        .lineLimit(1)
    }

    /// Antigravity's first group (Gemini) always; any other only once it has been used, so an untouched Claude/GPT
    /// allowance does not take a line.
    private var antigravityGroups: [AntigravityQuota.Group] {
        guard let groups = antigravity?.groups else { return [] }
        return groups.enumerated().filter { $0.offset == 0 || $0.element.isUsed }.map(\.element)
    }

    private func fiveHour(_ used: Double, _ resetsAt: Date?) -> LimitMeter {
        LimitMeter(label: "5h", used: used, resetsAt: resetsAt, resetStyle: .time, labelWidth: labelWidth)
    }

    private func week(_ used: Double, _ resetsAt: Date?) -> LimitMeter {
        LimitMeter(label: "Week", used: used, resetsAt: resetsAt, resetStyle: .weekday, labelWidth: labelWidth)
    }

    /// Side by side in the panel; in the edge rail's card one meter a line, their bars aligned, since the pair is
    /// about 260 pt beside the name in a 272 pt page (stress test 2026-11-11).
    @ViewBuilder
    private func meters(@ViewBuilder _ content: () -> some View) -> some View {
        if narrow {
            VStack(alignment: .leading, spacing: 4) { content() }
        } else {
            HStack(spacing: 12) { content() }
        }
    }

    private var labelWidth: CGFloat? { narrow ? 28 : nil }
}

struct LimitMeter: View {
    enum ResetStyle { case time, weekday }
    let label: String
    let used: Double
    /// nil for a window nothing has used yet (Antigravity gives no reset time then).
    let resetsAt: Date?
    let resetStyle: ResetStyle
    /// A fixed width for the label, so stacked meters line their bars up; nil sizes it to the text.
    var labelWidth: CGFloat? = nil

    var body: some View {
        let isReset = resetsAt.map { $0 < Date() } ?? false
        let shown = isReset ? 0 : used
        HStack(spacing: 5) {
            Text(label).frame(width: labelWidth, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(color(shown)).frame(width: 36 * min(1, shown / 100))
            }
            .frame(width: 36, height: 4)
            Text("\(Int(shown.rounded()))%").monospacedDigit()
            if let resetsAt, !isReset {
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
