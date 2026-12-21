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

    @Test func murmurGrokBotAndClaudeAreNotCallsByDefault() {
        #expect(NotCallApps.parse(NotCallApps.defaults)
                == [murmur, grokBot, "com.anthropic.claudefordesktop", "com.anthropic.claude-code"])
    }

    /// Isaac 2026-12-17: dictating to Claude paused breaks. The desktop app records in its helper.
    @Test func dictatingToClaudeIsNotACall() {
        var hold = CallHold()
        let claude = [app(200, "com.anthropic.claudefordesktop.helper", output: true), app(201, "com.anthropic.claude-code")]
        let answers = run(&hold, seconds: 60, claude, notCalls: NotCallApps.parse(NotCallApps.defaults))
        #expect(!answers.contains(true))
    }

    @Test func matchingTakesTheAppOrItsHelpers() {
        #expect(NotCallApps.contains(murmur, in: [murmur]))
        #expect(NotCallApps.contains(murmur + ".helper", in: [murmur]))
        #expect(!NotCallApps.contains(murmur + "x", in: [murmur]))
        #expect(!NotCallApps.contains(nil, in: [murmur]))
    }
}

/// macOS's Now Playing service reads audio to draw its music waveform and shows as recording, with no mic indicator
/// (call-pause.log, 2026-12-10: it recorded nonstop from 11:14 while Music played and held breaks "on a call" for
/// almost an hour). It is never a call, whatever the Settings list says.
@Suite struct SystemNotCallAppsTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let island: Int32 = 100

    @Test func theNowPlayingWaveformIsNeverACall() {
        var hold = CallHold()
        let service = AudioProcessInput(pid: 1950, isRunningInput: true, bundleID: "com.apple.MediaRemoteUIService")
        let answers = (0...600).map { s in
            hold.update(now: t0 + TimeInterval(s), processes: [service], camera: false, excluding: island, notCalls: [])
        }
        #expect(!answers.contains(true))
        #expect(hold.reason == nil)
    }

    @Test func anEmptySettingsListStillLeavesItOut() {
        #expect(NotCallApps.contains("com.apple.MediaRemoteUIService", in: []))
        #expect(!NotCallApps.contains("us.zoom.xos", in: []))
    }
}

/// Siri listening for "Hey Siri" shows as recording, with no mic indicator (call-pause.log, 2026-12-17: breaks paused
/// as a call by "Process 826", which was historicalaudiod, and by com.apple.CoreSpeech on Dec 12 and 13). The daemon
/// has no bundle ID, so it goes by its path.
@Suite struct SiriNotCallTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let island: Int32 = 100
    let daemon = AudioProcessInput(pid: 826, isRunningInput: true, path: "/usr/libexec/historicalaudiod")

    func answers(_ hold: inout CallHold, _ processes: [AudioProcessInput]) -> [Bool] {
        (0...600).map { s in
            hold.update(now: t0 + TimeInterval(s), processes: processes, camera: false, excluding: island, notCalls: [])
        }
    }

    @Test func theHeySiriDaemonIsNeverACall() {
        var hold = CallHold()
        #expect(!answers(&hold, [daemon]).contains(true))
        #expect(hold.reason == nil)
    }

    @Test func siriSpeechIsNeverACall() {
        var hold = CallHold()
        let speech = AudioProcessInput(pid: 1084, isRunningInput: true, bundleID: "com.apple.CoreSpeech")
        #expect(!answers(&hold, [speech]).contains(true))
    }

    @Test func aCallStillCountsWhileSiriListens() {
        var hold = CallHold()
        let zoom = AudioProcessInput(pid: 300, isRunningInput: true, bundleID: "us.zoom.xos")
        #expect(answers(&hold, [daemon, zoom]).last == true)
        #expect(hold.recorder == 300)
    }

    /// FaceTime records through avconferenced, and another daemon may carry a call too: only the exact path is left out.
    @Test func otherDaemonsWithoutABundleIDStillCount() {
        for path in ["/usr/libexec/avconferenced", "/tmp/historicalaudiod", nil] {
            var hold = CallHold()
            #expect(answers(&hold, [AudioProcessInput(pid: 900, isRunningInput: true, path: path)]).last == true)
        }
    }
}

/// What the pause log calls a recorder: its name, else its bundle ID, else its program, else its number.
@Suite struct RecorderLabelTests {
    @Test func theFirstKnownOfNameBundleIDAndProgram() {
        let zoom = AudioProcessInput(pid: 7, isRunningInput: true, bundleID: "us.zoom.xos", path: "/Applications/zoom.us")
        #expect(CallApps.recorderLabel(pid: 7, name: "Zoom", process: zoom) == "Zoom")
        #expect(CallApps.recorderLabel(pid: 7, name: nil, process: zoom) == "us.zoom.xos")
        let daemon = AudioProcessInput(pid: 8, isRunningInput: true, path: "/usr/libexec/somed")
        #expect(CallApps.recorderLabel(pid: 8, name: nil, process: daemon) == "somed")
        #expect(CallApps.recorderLabel(pid: 9, name: nil, process: nil) == "Process 9")
    }
}

/// A name made only of invisible characters is no name (MediaRemoteUIService's is a left-to-right mark, and the pause
/// log read "Breaks paused for a call:  has used the microphone").
@Suite struct CallAppNameTests {
    @Test func invisibleCharactersAreNoName() {
        #expect(CallApps.displayName(bundleID: "com.example.x", localizedName: "\u{200E}") == nil)
        #expect(CallApps.displayName(bundleID: "com.example.x", localizedName: "\u{200E}Tuple\u{200F} ") == "Tuple")
    }
}

/// 2026-12-21: Ardia's call ended at 10:48:50 (coreaudiod: recording "no", input IO stopped), but Ardia's helper still
/// read as recording until 11:05, and breaks stayed paused for a call. With no input device running anywhere, nobody
/// records, whatever a process says.
@Suite struct NoMicRunningTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let ardia = AudioProcessInput(pid: 6078, isRunningInput: true, isRunningOutput: true, bundleID: "com.ardia.browser.helper")

    @Test func aProcessCannotRecordWhenNoMicrophoneRuns() {
        let seen = MicrophoneUse.recording([ardia], anyInputRunning: false)
        #expect(seen == [AudioProcessInput(pid: 6078, isRunningInput: false, isRunningOutput: true,
                                           bundleID: "com.ardia.browser.helper")])
        var hold = CallHold()
        let answers = (0...60).map { s in
            hold.update(now: t0 + TimeInterval(s), processes: seen, camera: false, excluding: 100)
        }
        #expect(!answers.contains(true))
    }

    @Test func withAMicrophoneRunningNothingChanges() {
        #expect(MicrophoneUse.recording([ardia], anyInputRunning: true) == [ardia])
    }
}
