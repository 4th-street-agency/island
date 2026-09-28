import AppKit
import IslandCore

@MainActor
final class AgentsFeature: ObservableObject, IslandFeature {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var claudeToday = TokenTally()
    @Published private(set) var codexLimits: CodexRateLimits?
    @Published private(set) var hookInstalled = false
    @Published private(set) var lastError: String?
    var onWorkingChange: ((Bool) -> Void)?

    static let settingsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")

    private let hub: ActivityHub
    private var store = AgentSessionStore()
    private var inbox: AgentInboxReader?
    private let usage = ClaudeUsageTracker()
    private var running = false
    private var ticks = 0
    private var previous: [String: AgentSession.State] = [:]

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    func syncWithPrefs() {
        let enabled = Prefs.bool(.claudeEnabled) || Prefs.bool(.codexEnabled)
        if enabled, !running {
            running = true
            let inboxURL = IslandPaths.agentInbox()
            AgentInboxReader.trim(url: inboxURL)
            inbox = AgentInboxReader(url: inboxURL)
            refreshHookState()
            scan(now: Date(), includeCodex: true)
            refreshUsage(Date())
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let limits = CodexScanner.latestLimits(now: Date())
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let limits, self?.codexLimits == nil { self?.codexLimits = limits }
                    }
                }
            }
        } else if !enabled, running {
            running = false
            store = AgentSessionStore()
            publish(now: Date())
        }
    }

    // MARK: Claude Code hook

    func refreshHookState() {
        let settings = (try? Data(contentsOf: Self.settingsURL))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        hookInstalled = ClaudeHookInstaller.isInstalled(settings)
    }

    func connectClaude() {
        let executable = Bundle.main.executableURL?.path ?? "/Applications/Island.app/Contents/MacOS/Island"
        changeSettings { ClaudeHookInstaller.installing(into: $0, command: ClaudeHookInstaller.command(executable: executable)) }
    }

    func disconnectClaude() {
        changeSettings { ClaudeHookInstaller.removing(from: $0) }
    }

    private func changeSettings(_ transform: ([String: Any]) -> [String: Any]) {
        let stamp = String(Int(Date().timeIntervalSince1970))
        do {
            try ClaudeHookInstaller.update(settingsAt: Self.settingsURL, backupSuffix: stamp, transform)
            lastError = nil
        } catch {
            lastError = "Couldn't update ~/.claude/settings.json. Nothing was changed."
        }
        refreshHookState()
    }

    // MARK: Jump to the session's app

    @discardableResult
    func focus(_ session: AgentSession) -> Bool {
        if let pid = session.ownerPID, let app = ProcessTree.owningApp(of: pid) { return app.activate() }
        if let bundle = session.ownerBundleID,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { return app.activate() }
        if session.entrypoint == "claude-desktop",
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first {
            return app.activate()
        }
        return false
    }

    func focus(activityID: String) -> Bool {
        guard activityID.hasPrefix("agent."),
              let session = sessions.first(where: { "agent.\($0.id)" == activityID }) else { return false }
        return focus(session)
    }

    // MARK: Polling

    private func tick(_ now: Date) {
        guard running else { return }
        ticks += 1
        scan(now: now, includeCodex: ticks % 10 == 0)
        if ticks % 60 == 0 { refreshUsage(now) }
    }

    private func scan(now: Date, includeCodex: Bool) {
        if Prefs.bool(.claudeEnabled) {
            for line in inbox?.readNew() ?? [] { store.apply(line) }
            store.sync(claudeFiles: ClaudeSessionScanner.scan())
        } else {
            store.sync(claudeFiles: [])
        }
        if includeCodex {
            if Prefs.bool(.codexEnabled) {
                let summaries = CodexScanner.recentRollouts(within: 30 * 60, now: now).compactMap(CodexScanner.summary(of:))
                store.sync(codex: summaries)
                if let newest = summaries.compactMap(\.limits).max(by: { $0.observedAt < $1.observedAt }),
                   newest.observedAt > (codexLimits?.observedAt ?? .distantPast) {
                    codexLimits = newest
                }
            } else {
                store.sync(codex: [])
            }
        }
        store.prune(now: now)
        publish(now: now)
    }

    private func refreshUsage(_ now: Date) {
        guard Prefs.bool(.claudeEnabled) else { return }
        usage.refresh(now: now) { [weak self] tally in
            MainActor.assumeIsolated { self?.claudeToday = tally }
        }
    }

    private func publish(now: Date) {
        let sorted = store.sorted
        if sorted != sessions { sessions = sorted }
        onWorkingChange?(store.anyWorking)

        var waitingIDs = Set<String>()
        for session in sorted {
            if session.state.isWaiting {
                waitingIDs.insert(session.id)
                hub.send(.upsert(LiveActivity(
                    id: "agent.\(session.id)", kind: .agentWaiting, presentation: .compactWide,
                    startedAt: session.updatedAt, title: session.title, subtitle: "Needs you",
                    symbol: "hand.raised.fill", tintHex: "#FF5FA2")))
            }
            if previous[session.id] == .working, session.state == .idle || session.state == .finished {
                hub.send(.upsert(LiveActivity(
                    id: "agentDone.\(session.id)", kind: .agentDone, presentation: .peek, startedAt: now,
                    expiresAt: now.addingTimeInterval(4), title: "\(session.title) is done",
                    subtitle: session.source == .claude ? "Claude Code" : "Codex",
                    symbol: "checkmark.circle.fill", tintHex: "#34C759")))
            }
        }
        for (id, state) in previous where state.isWaiting && !waitingIDs.contains(id) {
            hub.send(.remove(id: "agent.\(id)"))
        }
        previous = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0.state) })
    }
}
