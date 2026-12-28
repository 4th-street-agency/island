import Foundation
import Testing
@testable import IslandCore

/// When Y, S and N may answer (Isaac 2026-12-28, "option a": only after a click on the prompt card itself, or opening it
/// from the menu bar; a click anywhere else, and a new prompt in front, turn them off).
@Suite struct PermissionArmingTests {
    final class Window {}
    let panel = Window(), rail = Window()
    var id: ObjectIdentifier { ObjectIdentifier(panel) }
    var other: ObjectIdentifier { ObjectIdentifier(rail) }

    func queue(_ ids: String...) -> PermissionQueue {
        var queue = PermissionQueue()
        for (offset, id) in ids.enumerated() {
            _ = queue.add(PendingPermission(id: id, session: "s", cwd: "/", tool: "Bash", summary: "ls", app: nil,
                                            time: Date(timeIntervalSince1970: Double(offset)), canAllowSession: false))
        }
        return queue
    }

    /// Armed for `queue`'s front in the panel.
    func armed(_ queue: PermissionQueue) -> PermissionArming {
        var arming = PermissionArming()
        arming.arm(id, for: queue.front!.id, in: queue)
        return arming
    }

    func y(_ arming: PermissionArming, _ queue: PermissionQueue) -> PermissionReply? {
        PermissionKeys.reply(for: "y", commandOptionOrControl: false, islandHasKeyboard: true, cardInFront: queue.front != nil,
                             armed: arming.isArmed(id, for: queue.front), canAllowSession: false)
    }

    @Test func aWaitingPromptStartsUnarmed() {
        var arming = PermissionArming()
        arming.queueChanged(to: queue("a"), byKey: false)
        #expect(y(arming, queue("a")) == nil)
    }

    @Test func aClickOnTheCardArmsThatWindowOnly() {
        let arming = armed(queue("a"))
        #expect(y(arming, queue("a")) == .allow)
        #expect(!arming.isArmed(other, for: queue("a").front))
    }

    /// A card still drawn for a prompt that is no longer in front, or not waiting at all.
    @Test func onlyTheFrontPromptsCardArms() {
        var arming = PermissionArming()
        arming.arm(id, for: "b", in: queue("a", "b"))
        #expect(y(arming, queue("a", "b")) == nil)
        arming.arm(id, for: "a", in: queue())
        #expect(y(arming, queue("a")) == nil)
    }

    /// The audit's case: every press disarms first, so a row's click leaves the keys off whether or not its app runs.
    @Test func aClickElsewhereDisarms() {
        var arming = armed(queue("a"))
        arming.disarm()
        #expect(y(arming, queue("a")) == nil)
    }

    @Test func aFrontChangedByTheTerminalOrAButtonDisarms() {
        var arming = armed(queue("a", "b"))
        arming.queueChanged(to: queue("b"), byKey: false)
        #expect(y(arming, queue("b")) == nil)
    }

    /// Even a change nobody reported: the arming names its prompt.
    @Test func anotherPromptInFrontIsNeverArmed() {
        #expect(y(armed(queue("a")), queue("b")) == nil)
    }

    /// An older prompt arriving late takes the front, then leaves: the first one is in front again, unarmed.
    @Test func aPromptBackInFrontStaysUnarmed() {
        var arming = armed(queue("a"))
        arming.queueChanged(to: queue("older", "a"), byKey: false)
        arming.queueChanged(to: queue("a"), byKey: false)
        #expect(y(arming, queue("a")) == nil)
    }

    @Test func aFrontChangedByAKeyStaysArmed() {
        var arming = armed(queue("a", "b", "c"))
        arming.queueChanged(to: queue("b", "c"), byKey: true)
        #expect(y(arming, queue("b", "c")) == .allow)
        arming.queueChanged(to: queue("c"), byKey: true)
        #expect(y(arming, queue("c")) == .allow)
        #expect(!arming.isArmed(other, for: queue("c").front))
    }

    @Test func aKeyAnswerNeverArmsWhatWasNotArmed() {
        var arming = PermissionArming()
        arming.queueChanged(to: queue("b"), byKey: true)
        #expect(y(arming, queue("b")) == nil)
    }

    @Test func aPromptBehindTheFrontChangesNothing() {
        var arming = armed(queue("a"))
        arming.queueChanged(to: queue("a", "b"), byKey: false)
        #expect(y(arming, queue("a", "b")) == .allow)
    }

    /// Y answers the last prompt, the panel keeps the keyboard, typing goes on, the next prompt arrives.
    @Test func answeringTheLastPromptDisarmsForTheNext() {
        var arming = armed(queue("a"))
        arming.queueChanged(to: queue(), byKey: true)
        arming.queueChanged(to: queue("b"), byKey: false)
        #expect(y(arming, queue("b")) == nil)
    }

    @Test func losingTheKeyboardDisarmsThatWindow() {
        var arming = armed(queue("a"))
        arming.disarm(other)
        #expect(y(arming, queue("a")) == .allow)
        arming.disarm(id)
        #expect(y(arming, queue("a")) == nil)
    }
}

/// A grant with no words is never offered (review of 2026-12-28): the button would allow something the card does not say.
@Test(arguments: ["", "  ", "\n"]) func aBlankSessionGrantIsNotOffered(_ grant: String) {
    let request = PermissionWireRequest(id: "a", session: "s", cwd: "/", tool: "Bash", summary: "ls", app: nil, time: Date(),
                                        canAllowSession: true, sessionGrant: grant)
    #expect(!PendingPermission(request: request).canAllowSession)
}
