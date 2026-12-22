import Foundation
import Testing
@testable import IslandCore

/// When Y, S and N may answer (audit of 2026-12-22: only after a deliberate act while a prompt waits).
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

    @Test func aWaitingPromptStartsUnarmedAndAnActArmsThatWindowOnly() {
        var arming = PermissionArming()
        arming.queueChanged(to: queue("a"))
        #expect(!arming.isArmed(id))
        arming.arm(id, waiting: queue("a"))
        #expect(arming.isArmed(id))
        #expect(!arming.isArmed(other))
        arming.arm(other, waiting: queue("a"))
        #expect(arming.isArmed(other))
        #expect(!arming.isArmed(id))
    }

    @Test func anActWithNothingWaitingArmsNothingLater() {
        var arming = PermissionArming()
        arming.arm(id, waiting: queue())
        arming.queueChanged(to: queue("a"))
        #expect(!arming.isArmed(id))
    }

    /// The audit's case: Y answers the last prompt, the panel keeps the keyboard, typing goes on, the next prompt arrives.
    @Test func answeringTheLastPromptDisarmsForTheNext() {
        var arming = PermissionArming()
        arming.arm(id, waiting: queue("a"))
        arming.queueChanged(to: queue())
        arming.queueChanged(to: queue("b"))
        #expect(!arming.isArmed(id))
    }

    @Test func answeringOneOfSeveralStaysArmed() {
        var arming = PermissionArming()
        arming.arm(id, waiting: queue("a", "b", "c"))
        arming.queueChanged(to: queue("b", "c"))
        arming.queueChanged(to: queue("c"))
        #expect(arming.isArmed(id))
    }

    @Test func losingTheKeyboardOrHandingItBackDisarms() {
        var arming = PermissionArming()
        arming.arm(id, waiting: queue("a"))
        arming.disarm(other)
        #expect(arming.isArmed(id))
        arming.disarm(id)
        #expect(!arming.isArmed(id))
        arming.arm(id, waiting: queue("a"))
        arming.disarm()
        #expect(!arming.isArmed(id))
    }
}
