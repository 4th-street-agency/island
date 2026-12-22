import AppKit
import IslandCore

/// The Claude Code permission prompts waiting for an answer (Isaac 2026-12-21: "build the agent approve and deny"): it
/// owns the socket the hooks connect to, the queue of prompts and the card's activity. Only `answer` ever sends an
/// answer, and only a click or a key calls it: a timeout, a close and Island quitting leave the terminal prompt as it was.
///
/// Known limit (spec "Terminal answers"): after a Yes in the terminal the card stays until the tool finishes, because
/// the transcript's result and `PostToolUse` both arrive only then. Claude Code is expected to ignore an answer sent in
/// that window.
@MainActor
final class PermissionPrompts: ObservableObject {
    @Published private(set) var queue = PermissionQueue()
    /// Called when the last waiting prompt has gone, however it went.
    var onEmptied: (() -> Void)?

    private let hub: ActivityHub
    private var server: PermissionServer?
    /// When the front prompt came to the front, or a card showing it came up, whichever was later (`PermissionCard.settle`).
    private var frontSince = Date.distantPast
    private var arming = PermissionArming()
    private var measured: (pending: PendingPermission, width: CGFloat, height: CGFloat)?
    private static let demoID = "demo.permission"

    init(hub: ActivityHub) {
        self.hub = hub
    }

    var isRunning: Bool { server != nil }

    /// Listens on the agent socket. Does nothing while running; after a failed start the next call tries again.
    func start() {
        guard server == nil else { return }
        let server = PermissionServer(
            path: IslandPaths.agentSocket().path,
            onRequest: { [weak self] request in self?.change { _ = $0.add(PendingPermission(request: request)) } },
            onClose: { [weak self] id in self?.change { _ = $0.remove(id: id) } })
        if server.start() { self.server = server }
    }

    /// Closes every waiting hook without an answer, so its terminal prompt stays as it was, and takes the card down.
    /// Not running, it leaves a demo card alone: it is called on every preference change.
    func stop() {
        guard let server else { return }
        server.stop()
        self.server = nil
        change { $0 = PermissionQueue() }
    }

    /// Answers the prompt `id`, the one its button was drawn for or its key was pressed for, if `PermissionCard.accepts`
    /// it: a press meant for another prompt never lands on this one.
    func answer(id: String, _ reply: PermissionReply) {
        guard PermissionCard.accepts(reply, for: id, in: queue, frontSince: frontSince, now: Date()) else { return }
        change { _ = $0.answer(id) }
        server?.send(reply, to: id)
    }

    /// The height the island's card needs for the front prompt. Kept until the prompt changes: every refresh asks.
    func islandCardHeight(width: CGFloat) -> CGFloat? {
        guard let front = queue.front else { return nil }
        if let measured, measured.pending == front, measured.width == width { return measured.height }
        let height = PermissionCardBody.islandHeight(for: front, width: width)
        measured = (front, width, height)
        return height
    }

    /// A click in `window`, or opening it from the menu bar or with a hotkey: from now on Y, S and N answer there.
    func armKeys(in window: NSWindow) { arming.arm(ObjectIdentifier(window), waiting: queue) }

    /// `window` lost the keyboard; nil for every window, when it was handed back or a press on a button ended.
    func disarmKeys(in window: NSWindow? = nil) {
        if let window { arming.disarm(ObjectIdentifier(window)) } else { arming.disarm() }
    }

    /// Y, S or N pressed while a card is in front, in the island's window or the edge rail's (`PermissionKeys`). The front
    /// is read once and answered by id. A held key's repeats never answer, or one long press would answer the next
    /// prompt as well. True when the key was one of them, so it goes nowhere else.
    func keyPressed(_ character: String?, modified: Bool, isRepeat: Bool, in window: NSWindow) -> Bool {
        guard let front = queue.front,
              let reply = PermissionKeys.reply(for: character, commandOptionOrControl: modified,
                                               islandHasKeyboard: window.isKeyWindow, cardInFront: true,
                                               armed: arming.isArmed(ObjectIdentifier(window)),
                                               canAllowSession: front.canAllowSession) else { return false }
        if !isRepeat { answer(id: front.id, reply) }
        return true
    }

    /// An inbox line that shows a prompt was answered in its terminal takes it down and tells its hook to leave.
    func apply(_ line: AgentHookLine) {
        var cleared: [PendingPermission] = []
        change { cleared = $0.apply(line) }
        for pending in cleared { server?.send(.dismiss, to: pending.id) }
    }

    /// A card showing the front prompt came up. The settle time starts again, so a click on what was there before (the
    /// panel closing, another tab) never lands on a button that has just appeared under it.
    func cardAppeared() {
        frontSince = Date()
    }

    /// `island://debug?demo=permission`: a card with no hook behind it, so answering it only takes it down.
    func showDemo() {
        change {
            _ = $0.add(PendingPermission(id: Self.demoID, session: Self.demoID, cwd: "/tmp/island-demo", tool: "Bash",
                                         summary: "touch island-demo.txt", app: nil, time: Date(), canAllowSession: true,
                                         sessionGrant: "Bash: touch:*"))
        }
    }

    func clearDemo() {
        change { _ = $0.remove(id: Self.demoID) }
    }

    /// The one way the queue changes: the settle time restarts with a new front, and the card follows. The activity is
    /// sent even when the front stays, so the menu bar items see a second session's prompt too.
    private func change(_ body: (inout PermissionQueue) -> Void) {
        var next = queue
        body(&next)
        guard next != queue else { return }
        let emptied = next.front == nil
        if next.front?.id != queue.front?.id { frontSince = Date() }
        queue = next
        arming.queueChanged(to: next)
        hub.send(PermissionCard.activity(for: next).map { .upsert($0) } ?? .remove(id: PermissionCard.activityID))
        if emptied { onEmptied?() }
    }
}
