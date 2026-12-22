import Testing
@testable import IslandCore

/// A click on a running recording. From the menu bar it stops (Isaac 2026-12-22: "When I'm just on my MacBook ... I
/// can't stop it in the menu bar with the recording icon").
@Suite("Recording click") struct RecordingClickTests {
    @Test func theMenuBarItemStopsTheRecording() {
        #expect(RecordingClick.make(from: .menuBar, isRecording: true, controlsShown: false) == .stop)
    }

    /// The controls card has nowhere to show on a rail only display, so having it "shown" must not swallow the click.
    @Test func theMenuBarItemStopsWithTheControlsShown() {
        #expect(RecordingClick.make(from: .menuBar, isRecording: true, controlsShown: true) == .stop)
    }

    @Test func theIslandsPillStillOpensTheControls() {
        #expect(RecordingClick.make(from: .island, isRecording: true, controlsShown: false) == .showControls)
        #expect(RecordingClick.make(from: .island, isRecording: true, controlsShown: true) == .leave)
    }

    @Test func theCountdownIsCancelledFromEither() {
        for source in [RecordingClick.Source.island, .menuBar] {
            #expect(RecordingClick.make(from: source, isRecording: false, controlsShown: false) == .stop)
        }
    }
}
