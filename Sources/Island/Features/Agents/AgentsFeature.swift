import AppKit
import IslandCore

@MainActor
final class AgentsFeature: ObservableObject, IslandFeature {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var claudeToday = TokenTally()
    @Published private(set) var codexLimits: CodexRateLimits?
    /// Antigravity CLI quota (`agy usage`), nil until read or while it is off.
    @Published private(set) var antigravity: AntigravityQuota?
    /// Grok Bot's weekly plan usage from its own cache, nil when there is none or it is off.
    @Published private(set) var grokBot: GrokBotUsage?
    @Published private(set) var hookInstalled = false
    @Published private(set) var cursorHookInstalled = false
    /// The tagged `PermissionRequest` entry is in `settings.json`: prompts can be answered from the island.
    @Published private(set) var permissionHookInstalled = false
    /// The switch is on but the socket could not start, so no prompt can reach the island. Settings says so.
    @Published private(set) var promptsFailed = false
    @Published private(set) var lastError: String?
    @Published private(set) var claudeLimits: ClaudeRateLimits?
    @Published private(set) var statusLineState: ClaudeStatusLineInstaller.State = .notInstalled
    var onWorkingChange: ((Bool) -> Void)?

    static let settingsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    static let cursorHooksURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cursor/hooks.json")

    /// The permission prompts waiting for an answer (Isaac 2026-12-21: "build the agent approve and deny").
    let prompts: PermissionPrompts

    private let hub: ActivityHub
    private var store = AgentSessionStore()
    private var inbox: AgentInboxReader?
    private let usage = ClaudeUsageTracker()
    private var running = false
    private var ticks = 0
    private var codexScanInFlight = false
    /// Bumped whenever a Codex scan's results must no longer apply (the feature stopped, or Codex was
    /// disabled and possibly re-enabled before a stale scan or fetch that started earlier could land).
    private var codexGeneration = 0
    private var previous: [String: AgentSession.State] = [:]
    /// True from start until the first publish: states restored from the replayed inbox never peek.
    private var restoring = false
    private var branchCache: [String: (branch: String?, at: Date)] = [:]
    private var antigravityLastFetch: Date?
    private var antigravityInFlight = false
    /// Bumped when the feature stops or Antigravity is turned off, so a read already running is dropped.
    private var antigravityGeneration = 0

    init(hub: ActivityHub) {
        self.hub = hub
        prompts = PermissionPrompts(hub: hub)
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    func syncWithPrefs() {
        let enabled = FeatureSwitch.agents.isOn
            && (Prefs.bool(.claudeEnabled) || Prefs.bool(.codexEnabled) || Prefs.bool(.cursorEnabled)
                || Prefs.bool(.antigravityEnabled) || Prefs.bool(.grokBotEnabled))
        if enabled, !running {
            running = true
            let inboxURL = IslandPaths.agentInbox()
            AgentInboxReader.trim(url: inboxURL)
            inbox = AgentInboxReader(url: inboxURL)
            refreshHookState()
            restoring = true
            scan(now: Date(), includeCodex: true, replayingInbox: true)
            refreshUsage(Date())
            refreshAntigravity(Date())
            refreshGrokBot()
            let generation = codexGeneration
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let limits = CodexScanner.latestLimits(now: Date())
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.codexGeneration == generation, self.running, Prefs.bool(.codexEnabled) else { return }
                        if let limits, self.codexLimits == nil { self.codexLimits = limits }
                    }
                }
            }
        } else if !enabled, running {
            running = false
            codexGeneration += 1
            codexScanInFlight = false
            stopAntigravity()
            grokBot = nil
            store = AgentSessionStore()
            publish(now: Date())
        }
        syncPrompts()
    }

    /// Prompts are served while Claude Code sessions are on and the permission entry is installed. It follows that entry
    /// alone, so a hand edit that removes the inbox hooks but keeps it still serves them.
    private func syncPrompts() {
        let wanted = running && Prefs.bool(.claudeEnabled) && permissionHookInstalled
        if wanted { prompts.start() } else { prompts.stop() }
        let failed = wanted && !prompts.isRunning
        if promptsFailed != failed { promptsFailed = failed }
    }

    // MARK: Claude Code hook

    func refreshHookState() {
        let settings = (try? Data(contentsOf: Self.settingsURL))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        hookInstalled = ClaudeHookInstaller.isInstalled(settings)
        permissionHookInstalled = ClaudePermissionHook.isInstalled(settings, executable: Self.executable)
        statusLineState = ClaudeStatusLineInstaller.state(of: settings)
        let cursorSettings = (try? Data(contentsOf: Self.cursorHooksURL))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        cursorHookInstalled = CursorHooksInstaller.isInstalled(cursorSettings)
        syncPrompts()
    }

    /// One settings write, one backup: the approval hooks, the permission hook (on by default once connected, Isaac
    /// 2026-12-21) and the status line that reports plan limits. A `PermissionRequest` value Island cannot read is left
    /// alone and never makes connecting fail.
    func connectClaude() {
        let executable = Self.executable
        changeSettings { settings in
            let withHooks = try ClaudeHookInstaller.installing(into: settings,
                                                           command: ClaudeHookInstaller.command(executable: executable))
            let withPrompts = ClaudePermissionHook.installingIfReadable(
                into: withHooks, command: ClaudePermissionHook.command(executable: executable))
            return ClaudeStatusLineInstaller.installing(into: withPrompts,
                                                        command: ClaudeStatusLineInstaller.command(executable: executable))
        }
    }

    func disconnectClaude() {
        changeSettings {
            ClaudeStatusLineInstaller.removing(
                from: ClaudePermissionHook.removing(from: ClaudeHookInstaller.removing(from: $0)))
        }
    }

    /// Settings, "Answer permission prompts in Island". The switch is the hook entry in `settings.json`, not a
    /// preference, so the file never disagrees with the switch, and Island never writes the file without a click (lead
    /// ruling 2026-12-21). Turning it on also reinstalls the inbox hooks, which adds `PostToolUse` to an older install.
    func setAnswersPrompts(_ on: Bool) {
        guard on else { return changeSettings { ClaudePermissionHook.removing(from: $0) } }
        let executable = Self.executable
        changeSettings { settings in
            let withHooks = try ClaudeHookInstaller.installing(into: settings,
                                                           command: ClaudeHookInstaller.command(executable: executable))
            return try ClaudePermissionHook.installing(into: withHooks,
                                                       command: ClaudePermissionHook.command(executable: executable))
        }
    }

    private static var executable: String {
        Bundle.main.executableURL?.path ?? "/Applications/Island.app/Contents/MacOS/Island"
    }

    private func changeSettings(_ transform: ([String: Any]) throws -> [String: Any]) {
        let stamp = String(Int(Date().timeIntervalSince1970))
        do {
            try ClaudeHookInstaller.update(settingsAt: Self.settingsURL, backupSuffix: stamp, transform)
            lastError = nil
        } catch {
            lastError = "Couldn't update ~/.claude/settings.json. Nothing was changed."
        }
        refreshHookState()
    }

    // MARK: Cursor hooks

    func connectCursor() {
        let executable = Self.executable
        changeCursorHooks { try CursorHooksInstaller.installing(into: $0, command: CursorHooksInstaller.command(executable: executable)) }
    }

    func disconnectCursor() {
        changeCursorHooks { CursorHooksInstaller.removing(from: $0) }
    }

    private func changeCursorHooks(_ transform: ([String: Any]) throws -> [String: Any]) {
        let stamp = String(Int(Date().timeIntervalSince1970))
        do {
            try CursorHooksInstaller.update(fileAt: Self.cursorHooksURL, backupSuffix: stamp, transform)
            lastError = nil
        } catch {
            lastError = "Couldn't update ~/.cursor/hooks.json. Nothing was changed."
        }
        refreshHookState()
    }

    // MARK: Jump to the session's app

    /// Every click that goes to a session (its row, its waiting pill, Jump) ends here, so each gives the keyboard back,
    /// but only when an app came forward: with none, the click did nothing and the user is still in the island. Y, S and N
    /// are off from here on either way (Isaac 2026-12-28, "option a").
    @discardableResult
    func focus(_ session: AgentSession) -> Bool {
        prompts.disarmKeys()
        return bringForward(owningApp(session))
    }

    func focus(activityID: String) -> Bool {
        guard let session = session(activityID: activityID) else { return false }
        return focus(session)
    }

    /// Jump on a permission card: the session's own app, else the app its hook said it runs in.
    @discardableResult
    func focus(sessionID: String, app: String?) -> Bool {
        prompts.disarmKeys()
        if let session = sessions.first(where: { $0.id == sessionID }), focus(session) { return true }
        guard let app else { return false }
        return bringForward(NSRunningApplication.runningApplications(withBundleIdentifier: app).first)
    }

    private func bringForward(_ app: NSRunningApplication?) -> Bool {
        guard let app, app.activate() else { return false }
        KeyboardHandBack.now()
        return true
    }

    func cardTitle(for pending: PendingPermission) -> String {
        PermissionCard.title(for: pending, sessions: sessions)
    }

    /// The name of the app `focus(activityID:)` would switch to, for a menu bar item's VoiceOver help (final review
    /// 2026-11-11); nil when there is none.
    func appName(activityID: String) -> String? {
        session(activityID: activityID).flatMap(owningApp)?.localizedName
    }

    /// The app that runs a session: its owner process, else its owner bundle, else Claude for desktop.
    private func owningApp(_ session: AgentSession) -> NSRunningApplication? {
        if let pid = session.ownerPID, let app = ProcessTree.owningApp(of: pid) { return app }
        if let bundle = session.ownerBundleID,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { return app }
        if session.entrypoint == "claude-desktop" {
            return NSRunningApplication.runningApplications(withBundleIdentifier: AgentHookCompactor.claudeDesktop).first
        }
        return nil
    }

    private func session(activityID: String) -> AgentSession? {
        sessions.first { activityID == "agent.\($0.id)" || activityID == "agentPeek.\($0.id)" }
    }

    // MARK: Polling

    private func tick(_ now: Date) {
        guard running else { return }
        ticks += 1
        scan(now: now, includeCodex: ticks % 10 == 0)
        if ticks % 5 == 1 { loadClaudeLimits(now) }
        if ticks % 60 == 0 { refreshUsage(now) }
        if ticks % 10 == 2 { refreshAntigravity(now) }
        if ticks % 30 == 3 { refreshGrokBot() }
    }

    // MARK: Antigravity and Grok Bot usage

    /// Runs `agy usage` off the main thread when `AntigravityRefresh` says it is due.
    private func refreshAntigravity(_ now: Date) {
        guard Prefs.bool(.antigravityEnabled) else {
            stopAntigravity()
            return
        }
        guard !antigravityInFlight else { return }
        let lastFetch = antigravityLastFetch, generation = antigravityGeneration
        antigravityInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard AntigravityRefresh.isDue(now: now, lastFetch: lastFetch,
                                           lastActivity: AntigravityUsageReader.lastActivity()) else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.antigravityGeneration == generation else { return }
                        self.antigravityInFlight = false
                    }
                }
                return
            }
            let quota = AntigravityUsageReader.fetch(now: now)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.antigravityGeneration == generation else { return }
                    self.antigravityInFlight = false
                    self.antigravityLastFetch = now
                    guard self.running, Prefs.bool(.antigravityEnabled) else { return }
                    // A failed read (signed out, offline) keeps the last good one; its meters read 0 once it resets.
                    if let quota, quota != self.antigravity { self.antigravity = quota }
                }
            }
        }
    }

    private func stopAntigravity() {
        antigravityGeneration += 1
        antigravityInFlight = false
        antigravityLastFetch = nil
        antigravity = nil
    }

    private func refreshGrokBot() {
        guard Prefs.bool(.grokBotEnabled) else {
            grokBot = nil
            return
        }
        let usage = GrokBotUsageReader.read()
        if usage != grokBot { grokBot = usage }
    }

    private func loadClaudeLimits(_ now: Date) {
        guard Prefs.bool(.claudeEnabled),
              let data = try? Data(contentsOf: IslandPaths.claudeLimits()),
              let limits = try? JSONDecoder().decode(ClaudeRateLimits.self, from: data) else { return }
        let current = limits.current(at: now)
        let next = current.isEmpty ? nil : current
        if next != claudeLimits { claudeLimits = next }
    }

    /// `replayingInbox` is the first read of a new inbox reader, which replays every line still in the file.
    private func scan(now: Date, includeCodex: Bool, replayingInbox: Bool = false) {
        // The inbox carries both Claude Code and Cursor lines (`--hook` and `--hook-cursor` share it),
        // so it must always be drained; only which lines get applied depends on each source's toggle.
        for line in inbox?.readNew() ?? [] {
            let isCursor = line.event.hasPrefix("cursor.")
            guard Prefs.bool(isCursor ? .cursorEnabled : .claudeEnabled) else { continue }
            store.apply(line)
            if !isCursor { prompts.apply(line) }
        }
        if Prefs.bool(.claudeEnabled) {
            store.sync(claudeFiles: ClaudeSessionScanner.scan())
        } else {
            store.removeSessions(from: .claude)
        }
        if !Prefs.bool(.cursorEnabled) { store.removeSessions(from: .cursor) }
        if replayingInbox { store.downgradeStaleAlerts(now: now) }
        store.promotePendingCursor(now: now)
        guard includeCodex else {
            store.prune(now: now)
            publish(now: now)
            return
        }
        guard Prefs.bool(.codexEnabled) else {
            store.sync(codex: [])
            store.prune(now: now)
            publish(now: now)
            return
        }
        scanCodex(now: now)
    }

    /// Rollout listing and reading touch disk (directory scans, up to ~1.25 MB per rollout) and must not
    /// block the once-a-second main-thread tick. Runs off main, then hops back to apply the results.
    /// Skips a new scan while one is already in flight rather than piling up work on the background queue.
    private func scanCodex(now: Date) {
        guard !codexScanInFlight else {
            store.prune(now: now)
            publish(now: now)
            return
        }
        codexScanInFlight = true
        let generation = codexGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let summaries = CodexScanner.recentRollouts(within: 30 * 60, now: now).compactMap(CodexScanner.summary(of:))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // A stale generation means the feature stopped (or Codex was disabled, possibly re-enabled
                    // since): codexScanInFlight was already reset there, so this scan must not touch it again.
                    guard let self, self.codexGeneration == generation else { return }
                    self.codexScanInFlight = false
                    guard self.running, Prefs.bool(.codexEnabled) else { return }
                    self.store.sync(codex: summaries)
                    if let newest = summaries.compactMap(\.limits).max(by: { $0.observedAt < $1.observedAt }),
                       newest.observedAt > (self.codexLimits?.observedAt ?? .distantPast) {
                        self.codexLimits = newest
                    }
                    self.store.prune(now: now)
                    self.publish(now: now)
                }
            }
        }
    }

    private func refreshUsage(_ now: Date) {
        guard Prefs.bool(.claudeEnabled) else { return }
        usage.refresh(now: now) { [weak self] tally in
            MainActor.assumeIsolated { self?.claudeToday = tally }
        }
    }

    private func publish(now: Date) {
        let sorted = AgentTitle.distinguished(store.sorted.map { session in
            var session = session
            if let cwd = session.cwd { session.branch = branch(forDirectory: cwd, now: now) }
            return session
        })
        if sorted != sessions { sessions = sorted }
        onWorkingChange?(store.anyWorking)

        let pillText = AgentWaitingText.pill(for: sorted.filter { $0.state.isWaiting })
        var waitingIDs = Set<String>()
        for session in sorted {
            if case .waiting(let message) = session.state {
                waitingIDs.insert(session.id)
                let wasWaiting = previous[session.id]?.isWaiting ?? false
                if !wasWaiting, !restoring {
                    hub.send(.upsert(LiveActivity(
                        id: "agentPeek.\(session.id)", kind: .agentWaiting, presentation: .peek,
                        startedAt: now, expiresAt: now.addingTimeInterval(4),
                        title: "\(session.title) needs you", subtitle: message,
                        symbol: "hand.raised.fill", tintHex: "#FF5FA2", priority: 91)))
                }
                hub.send(.upsert(LiveActivity(
                    id: "agent.\(session.id)", kind: .agentWaiting, presentation: .compact,
                    startedAt: session.updatedAt, subtitle: pillText,
                    symbol: "hand.raised.fill", tintHex: "#FF5FA2", clickActionable: true)))
            }
            if previous[session.id] == .working, session.state == .idle || session.state == .finished,
               AgentDoneNotice.shouldNotify(enabled: Prefs.bool(.agentsDoneNotice),
                                            workStartedAt: session.workStartedAt, finishedAt: session.updatedAt) {
                hub.send(.upsert(LiveActivity(
                    id: "agentDone.\(session.id)", kind: .agentDone, presentation: .peek, startedAt: now,
                    expiresAt: now.addingTimeInterval(4), title: "\(session.title) is done",
                    subtitle: sourceLabel(session.source),
                    symbol: "checkmark.circle.fill", tintHex: "#34C759")))
            }
        }
        for (id, state) in previous where state.isWaiting && !waitingIDs.contains(id) {
            hub.send(.remove(id: "agent.\(id)"))
            hub.send(.remove(id: "agentPeek.\(id)"))
        }
        previous = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0.state) })
        restoring = false
    }

    /// A directory's branch, re-read at most every 10 seconds.
    private func branch(forDirectory cwd: String, now: Date) -> String? {
        if let cached = branchCache[cwd], now.timeIntervalSince(cached.at) < 10 { return cached.branch }
        let branch = BranchReader.branch(inDirectory: cwd)
        branchCache[cwd] = (branch, now)
        return branch
    }

    private func sourceLabel(_ source: AgentSession.Source) -> String {
        switch source {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        }
    }
}
