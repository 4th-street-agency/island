import Testing
@testable import IslandCore

/// Both Command keys together as a shortcut (Isaac 2026-12-02: area capture on "cmd+cmd (left and right)").
@Suite("Both Command keys") struct BothCommandChordTests {
    private static let left = BothCommandChord.leftCommand | BothCommandChord.command
    private static let right = BothCommandChord.rightCommand | BothCommandChord.command
    private static let both = left | right
    private static let shift: UInt = 1 << 17

    private enum Step { case flags(UInt), key(UInt) }

    /// Feeds the steps through a fresh chord; one result per flags step, true where it fired.
    private func fires(_ steps: [Step]) -> [Bool] {
        var chord = BothCommandChord()
        var out: [Bool] = []
        for step in steps {
            switch step {
            case .flags(let flags): out.append(chord.flagsChanged(flags))
            case .key(let flags): chord.keyDown(flags)
            }
        }
        return out
    }

    @Test func firesWhenTheSecondCommandGoesDown() {
        #expect(fires([.flags(Self.left), .flags(Self.both)]) == [false, true])
    }

    @Test func eitherOrderWorks() {
        #expect(fires([.flags(Self.right), .flags(Self.both)]) == [false, true])
    }

    @Test func firesOnceUntilBothAreLetGo() {
        let steps: [Step] = [.flags(Self.left), .flags(Self.both), .flags(Self.left), .flags(Self.both),
                             .flags(0), .flags(Self.right), .flags(Self.both)]
        #expect(fires(steps) == [false, true, false, false, false, false, true])
    }

    @Test func anotherModifierSpoilsIt() {
        // Letting go of Shift with both Commands still down does not fire either.
        let steps: [Step] = [.flags(Self.left | Self.shift), .flags(Self.both | Self.shift), .flags(Self.both)]
        #expect(fires(steps) == [false, false, false])
    }

    @Test func aKeyPressedWithCommandSpoilsIt() {
        // Command-Tab, then the other Command: a shortcut in progress, not the chord.
        let steps: [Step] = [.flags(Self.left), .key(Self.left), .flags(Self.both),
                             .flags(0), .flags(Self.left), .flags(Self.both)]
        #expect(fires(steps) == [false, false, false, false, true])
    }

    @Test func aKeyWithoutCommandLeavesItArmed() {
        #expect(fires([.key(0), .flags(Self.left), .flags(Self.both)]) == [false, true])
    }

    @Test func storedAsItsOwnShortcut() {
        let chord = CaptureShortcut.bothCommand
        #expect(chord.isBothCommand)
        #expect(CaptureShortcut(stored: chord.stored) == chord)
        #expect(chord.display == "Left ⌘ + Right ⌘")
        #expect(!CaptureShortcut.defaultFor(.area).isBothCommand)
    }
}
