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
    /// Published, so the card can show when its keys are live.
    @Published private(set) var arming = PermissionArming()
    private var pressMonitor: Any?
    /// The last press was a plain left one: a tap gesture also ends for a right or a middle click.
    private var leftPress = false
    private var measured: (pending: PendingPermission, width: CGFloat, height: CGFloat)?
    private static let demoID = "demo.permission"

    init(hub: ActivityHub) {
        self.hub = hub
        // Every press in any of Island's windows turns the keys off before a view sees it. Only the card's own click, which
        // ends on the release, turns them on again (Isaac 2026-12-28, "option a"). AppKit calls the monitors in no fixed
        // order, so one that takes a press for itself has to turn them off too: the edge rail's does.
        pressMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            let left = event.type == .leftMouseDown && !event.modifierFlags.contains(.control)
            MainActor.assumeIsolated {
                self?.leftPress = left
                self?.disarmKeys()
            }
            return event
        }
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
    func answer(id: String, _ reply: PermissionReply, byKey: Bool = false) {
        guard PermissionCard.accepts(reply, for: id, in: queue, frontSince: frontSince, now: Date()) else { return }
        change(byKey: byKey) { _ = $0.answer(id) }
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

    /// The card of `id`, drawn in `window`, was clicked outside its buttons: the window takes the keyboard, and Y, S and N
    /// answer there now. Not in its first half second, when the click was meant for what was there before.
    func cardClicked(id: String, in window: ObjectIdentifier?) {
        guard leftPress, queue.front?.id == id, PermissionCard.mayAnswer(frontSince: frontSince, now: Date()),
              let window = NSApp.windows.first(where: { ObjectIdentifier($0) == window }) else { return }
        if !window.isKeyWindow { window.makeKey() }
        arming.arm(ObjectIdentifier(window), for: id, in: queue)
    }

    /// The prompt's own menu bar item opened it in `window`. A key still answers only while that window has
    /// the keyboard (`PermissionKeys`).
    func openedFromMenuBar(in window: NSWindow) {
        if let front = queue.front { arming.arm(ObjectIdentifier(window), for: front.id, in: queue) }
    }

    /// `window` lost the keyboard or no longer shows the card; nil for every window.
    func disarmKeys(in window: NSWindow? = nil) {
        var next = arming
        if let window { next.disarm(ObjectIdentifier(window)) } else { next.disarm() }
        if next != arming { arming = next }
    }

    /// Y, S or N pressed while a card is in front, in the island's window or the edge rail's (`PermissionKeys`). The front
    /// is read once and answered by id. A held key's repeats never answer, or one long press would answer the next
    /// prompt as well. True when the key was one of them, so it goes nowhere else.
    func keyPressed(_ character: String?, modified: Bool, isRepeat: Bool, in window: NSWindow) -> Bool {
        guard let front = queue.front,
              let reply = PermissionKeys.reply(for: character, commandOptionOrControl: modified,
                                               islandHasKeyboard: window.isKeyWindow, cardInFront: true,
                                               armed: arming.isArmed(ObjectIdentifier(window), for: front),
                                               canAllowSession: front.canAllowSession) else { return false }
        if !isRepeat { answer(id: front.id, reply, byKey: true) }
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
    private func change(byKey: Bool = false, _ body: (inout PermissionQueue) -> Void) {
        var next = queue
        body(&next)
        guard next != queue else { return }
        let emptied = next.front == nil
        if next.front?.id != queue.front?.id { frontSince = Date() }
        queue = next
        arming.queueChanged(to: next, byKey: byKey)
        hub.send(PermissionCard.activity(for: next).map { .upsert($0) } ?? .remove(id: PermissionCard.activityID))
        if emptied { onEmptied?() }
    }
}
