import Foundation
import Testing
@testable import IslandCore

@Suite struct NowPlayingTests {
    func state(_ line: String) -> NowPlaying? {
        if case .state(let value)? = NowPlayingDecoder.decode(line) { return value }
        return nil
    }

    @Test func decodesAStateLine() throws {
        let line = #"{"type":"state","title":"Love Never Fails (Live)","artist":"Jesus Culture","album":"","duration":357,"elapsed":292,"rate":1,"timestamp":1000,"playing":true,"pid":812,"artwork":"AAEC"}"#
        let value = try #require(state(line))
        #expect(value.title == "Love Never Fails (Live)")
        #expect(value.artist == "Jesus Culture")
        #expect(value.duration == 357)
        #expect(value.isPlaying)
        #expect(value.processID == 812)
        #expect(value.artwork == Data([0, 1, 2]))
        #expect(value.hasContent)
    }

    @Test func decodesClearAndIgnoresEverythingElse() {
        #expect(NowPlayingDecoder.decode(#"{"type":"clear"}"#) == .clear)
        #expect(NowPlayingDecoder.decode(#"{"type":"error","message":"MediaRemote did not load"}"#) == nil)
        #expect(NowPlayingDecoder.decode("not json") == nil)
    }

    @Test func elapsedAdvancesWhilePlayingAndClampsToDuration() throws {
        let value = try #require(state(#"{"type":"state","title":"A","duration":120,"elapsed":100,"rate":1,"timestamp":1000,"playing":true}"#))
        #expect(value.elapsed(at: Date(timeIntervalSince1970: 1010)) == 110)
        #expect(value.elapsed(at: Date(timeIntervalSince1970: 1100)) == 120)
        #expect(value.progress(at: Date(timeIntervalSince1970: 1010)) == 110.0 / 120.0)
    }

    @Test func pausedElapsedStaysPut() throws {
        let value = try #require(state(#"{"type":"state","title":"A","duration":120,"elapsed":40,"rate":0,"timestamp":1000,"playing":false}"#))
        #expect(value.elapsed(at: Date(timeIntervalSince1970: 1500)) == 40)
    }

    @Test func zeroDurationMeansLive() throws {
        let value = try #require(state(#"{"type":"state","title":"Radio","duration":0,"elapsed":10,"rate":1,"timestamp":1000,"playing":true}"#))
        #expect(value.duration == nil)
        #expect(value.progress(at: Date(timeIntervalSince1970: 1001)) == nil)
    }

    @Test func emptyTitleHasNoContent() throws {
        let value = try #require(state(#"{"type":"state","title":"","playing":false}"#))
        #expect(!value.hasContent)
    }

    @Test func commandsSerializeToWireLines() {
        #expect(MediaCommand.togglePlayPause.wireLine == "toggle")
        #expect(MediaCommand.next.wireLine == "next")
        #expect(MediaCommand.previous.wireLine == "previous")
        #expect(MediaCommand.play.wireLine == "play")
        #expect(MediaCommand.pause.wireLine == "pause")
        #expect(MediaCommand.seek(42.5).wireLine == "seek 42.5")
    }
}
