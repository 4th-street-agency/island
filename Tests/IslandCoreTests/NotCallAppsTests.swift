import Foundation
import Testing
@testable import IslandCore

/// Apps that use the microphone without being on a call, such as dictation and voice assistants (Isaac 2026-12-03:
/// Grok Bot held the microphone for 13 minutes twice and Murmur dictated for 36 s, and breaks paused as a call).
@Suite struct NotCallAppsTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let island: Int32 = 100
    let murmur = "com.isaacwinters.murmur"
    let grokBot = "com.anysphere.sand"

    func app(_ pid: Int32, _ bundleID: String?, input: Bool = true, output: Bool = false) -> AudioProcessInput {
        AudioProcessInput(pid: pid, isRunningInput: input, isRunningOutput: output, bundleID: bundleID)
    }

    /// Each second from `t0` for `seconds` (inclusive), `processes` as given. Every answer, in order.
    func run(_ hold: inout CallHold, seconds: Int, _ processes: [AudioProcessInput], notCalls: Set<String>) -> [Bool] {
        (0...seconds).map { s in
            hold.update(now: t0 + TimeInterval(s), processes: processes, camera: false, excluding: island,
                        notCalls: notCalls)
        }
    }

    @Test func anIgnoredAppRecordingIsNeverACall() {
        var hold = CallHold()
        let answers = run(&hold, seconds: 60, [app(200, murmur, output: true)], notCalls: [murmur])
        #expect(!answers.contains(true))
        #expect(hold.lastSignalAt == nil)
        #expect(hold.recorder == nil)
    }

    @Test func anIgnoredAppsHelperIsIgnoredToo() {
        var hold = CallHold()
        let answers = run(&hold, seconds: 30, [app(200, grokBot + ".helper")], notCalls: [grokBot])
        #expect(!answers.contains(true))
    }

    @Test func anAppWhoseIDOnlyStartsTheSameStillCounts() {
        var hold = CallHold()
        let answers = run(&hold, seconds: 15, [app(200, grokBot + "box")], notCalls: [grokBot])
        #expect(answers.last == true)
    }

    @Test func aCallAppStillCountsWhileAnIgnoredOneRecords() {
        var hold = CallHold()
        let answers = run(&hold, seconds: 15, [app(200, murmur), app(300, "us.zoom.xos")], notCalls: [murmur])
        #expect(answers.last == true)
        #expect(hold.recorder == 300)
    }

    @Test func withNoListEveryAppStillCounts() {
        var hold = CallHold()
        let answers = run(&hold, seconds: 15, [app(200, murmur)], notCalls: [])
        #expect(answers.last == true)
    }

    @Test func theStoredListIsCommaSeparatedBundleIDs() {
        #expect(NotCallApps.parse(" com.a ,com.b,,com.a") == ["com.a", "com.b"])
        #expect(NotCallApps.parse("").isEmpty)
    }

    @Test func murmurAndGrokBotAreNotCallsByDefault() {
        #expect(NotCallApps.parse(NotCallApps.defaults) == [murmur, grokBot])
    }

    @Test func matchingTakesTheAppOrItsHelpers() {
        #expect(NotCallApps.contains(murmur, in: [murmur]))
        #expect(NotCallApps.contains(murmur + ".helper", in: [murmur]))
        #expect(!NotCallApps.contains(murmur + "x", in: [murmur]))
        #expect(!NotCallApps.contains(nil, in: [murmur]))
    }
}
