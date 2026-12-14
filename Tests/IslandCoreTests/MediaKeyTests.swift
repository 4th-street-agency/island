import Testing
@testable import IslandCore

@Suite struct MediaKeyTests {
    /// Builds data1 the way the HID system does: key code in the high 16 bits, state in bits 8 to 15, repeat in bit 0.
    func data1(_ code: Int, down: Bool, repeating: Bool = false) -> Int {
        (code << 16) | ((down ? 0x0A : 0x0B) << 8) | (repeating ? 1 : 0)
    }

    let active = MediaKeyContext(tapActive: true, volumeAvailable: true, brightnessAvailable: true)

    // MARK: Decoding

    @Test func decodesTheFiveKeysWeTake() {
        #expect(MediaKeyEvent(subtype: 8, data1: data1(0, down: true)) == MediaKeyEvent(key: .volumeUp, isDown: true, isRepeat: false))
        #expect(MediaKeyEvent(subtype: 8, data1: data1(1, down: true))?.key == .volumeDown)
        #expect(MediaKeyEvent(subtype: 8, data1: data1(2, down: true))?.key == .brightnessUp)
        #expect(MediaKeyEvent(subtype: 8, data1: data1(3, down: true))?.key == .brightnessDown)
        #expect(MediaKeyEvent(subtype: 8, data1: data1(7, down: true))?.key == .mute)
    }

    @Test func decodesKeyUpAndRepeat() {
        #expect(MediaKeyEvent(subtype: 8, data1: data1(0, down: false)) == MediaKeyEvent(key: .volumeUp, isDown: false, isRepeat: false))
        #expect(MediaKeyEvent(subtype: 8, data1: data1(1, down: true, repeating: true)) == MediaKeyEvent(key: .volumeDown, isDown: true, isRepeat: true))
    }

    @Test func ignoresOtherSubtypesAndKeys() {
        #expect(MediaKeyEvent(subtype: 7, data1: data1(0, down: true)) == nil)
        for code in [16, 17, 18, 19, 20, 21, 22] {
            #expect(MediaKeyEvent(subtype: 8, data1: data1(code, down: true)) == nil)
        }
        #expect(MediaKeyEvent(subtype: 8, data1: (0 << 16) | (0x0C << 8)) == nil)
    }

    @Test func encodesAuxControlKeysTheWayTheyDecode() {
        #expect(MediaKeyEvent.auxControlData1(keyType: 0, isDown: true) == data1(0, down: true))
        #expect(MediaKeyEvent.auxControlData1(keyType: 16, isDown: false) == data1(16, down: false))
        #expect(MediaKeyEvent(subtype: MediaKeyEvent.auxControlSubtype,
                              data1: MediaKeyEvent.auxControlData1(keyType: 7, isDown: true))?.key == .mute)
    }

    @Test func aPostedPlayKeyIsNotIslandsToTake() {
        // The trackpad's Play/Pause fallback posts NX_KEYTYPE_PLAY; Island's own tap must pass it through.
        #expect(MediaKeyEvent.playKeyType == 16)
        for down in [true, false] {
            #expect(MediaKeyEvent(subtype: MediaKeyEvent.auxControlSubtype,
                                  data1: MediaKeyEvent.auxControlData1(keyType: MediaKeyEvent.playKeyType, isDown: down)) == nil)
        }
    }

    // MARK: Decision

    @Test func passesEverythingThroughWhenTheTapIsNotActive() {
        let off = MediaKeyContext(tapActive: false, volumeAvailable: true, brightnessAvailable: true)
        let down = MediaKeyEvent(key: .volumeUp, isDown: true, isRepeat: false)
        #expect(MediaKeyPolicy.decide(down, fine: false, context: off) == .passThrough)
    }

    @Test func tapRunsOnlyWithHUDHideAndTrust() {
        #expect(MediaKeyPolicy.tapShouldRun(hudEnabled: true, hideSystem: true, trusted: true))
        #expect(!MediaKeyPolicy.tapShouldRun(hudEnabled: false, hideSystem: true, trusted: true))
        #expect(!MediaKeyPolicy.tapShouldRun(hudEnabled: true, hideSystem: false, trusted: true))
        #expect(!MediaKeyPolicy.tapShouldRun(hudEnabled: true, hideSystem: true, trusted: false))
    }

    @Test func consumesKeyDownsWithTheirAction() {
        let up = MediaKeyEvent(key: .volumeUp, isDown: true, isRepeat: false)
        let down = MediaKeyEvent(key: .volumeDown, isDown: true, isRepeat: false)
        let mute = MediaKeyEvent(key: .mute, isDown: true, isRepeat: false)
        let bright = MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: false)
        let dim = MediaKeyEvent(key: .brightnessDown, isDown: true, isRepeat: false)
        #expect(MediaKeyPolicy.decide(up, fine: false, context: active) == .consume(.volume(up: true, fine: false)))
        #expect(MediaKeyPolicy.decide(down, fine: true, context: active) == .consume(.volume(up: false, fine: true)))
        #expect(MediaKeyPolicy.decide(mute, fine: false, context: active) == .consume(.toggleMute))
        #expect(MediaKeyPolicy.decide(bright, fine: false, context: active) == .consume(.brightness(up: true, fine: false)))
        #expect(MediaKeyPolicy.decide(dim, fine: true, context: active) == .consume(.brightness(up: false, fine: true)))
    }

    @Test func consumesKeyUpsWithoutActing() {
        for key in [MediaKey.volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown] {
            #expect(MediaKeyPolicy.decide(MediaKeyEvent(key: key, isDown: false, isRepeat: false), fine: false, context: active) == .consume(nil))
        }
    }

    @Test func holdingVolumeRepeatsButHoldingMuteDoesNotToggleAgain() {
        let heldUp = MediaKeyEvent(key: .volumeUp, isDown: true, isRepeat: true)
        let heldMute = MediaKeyEvent(key: .mute, isDown: true, isRepeat: true)
        #expect(MediaKeyPolicy.decide(heldUp, fine: false, context: active) == .consume(.volume(up: true, fine: false)))
        #expect(MediaKeyPolicy.decide(heldMute, fine: false, context: active) == .consume(nil))
    }

    @Test func passesVolumeThroughWhenTheOutputHasNoSoftwareVolume() {
        let noVolume = MediaKeyContext(tapActive: true, volumeAvailable: false, brightnessAvailable: true)
        for key in [MediaKey.volumeUp, .volumeDown, .mute] {
            #expect(MediaKeyPolicy.decide(MediaKeyEvent(key: key, isDown: true, isRepeat: false), fine: false, context: noVolume) == .passThrough)
            #expect(MediaKeyPolicy.decide(MediaKeyEvent(key: key, isDown: false, isRepeat: false), fine: false, context: noVolume) == .passThrough)
        }
        let bright = MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: false)
        #expect(MediaKeyPolicy.decide(bright, fine: false, context: noVolume) == .consume(.brightness(up: true, fine: false)))
    }

    @Test func passesBrightnessThroughWhenTheDisplayCannotChange() {
        let noBrightness = MediaKeyContext(tapActive: true, volumeAvailable: true, brightnessAvailable: false)
        for key in [MediaKey.brightnessUp, .brightnessDown] {
            #expect(MediaKeyPolicy.decide(MediaKeyEvent(key: key, isDown: true, isRepeat: false), fine: false, context: noBrightness) == .passThrough)
            #expect(MediaKeyPolicy.decide(MediaKeyEvent(key: key, isDown: false, isRepeat: false), fine: false, context: noBrightness) == .passThrough)
        }
        let up = MediaKeyEvent(key: .volumeUp, isDown: true, isRepeat: false)
        #expect(MediaKeyPolicy.decide(up, fine: false, context: noBrightness) == .consume(.volume(up: true, fine: false)))
    }

    // MARK: Overlay strategy

    @Test func pausesOSDUIHelperOnlyBeforeMacOS26AndOnlyWithoutTrust() {
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: true, osMajor: 27) == .keyTap)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: true, osMajor: 15) == .keyTap)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: false, osMajor: 15) == .pauseHelper)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: false, osMajor: 25) == .pauseHelper)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: false, osMajor: 26) == .none)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: true, trusted: false, osMajor: 27) == .none)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: true, hideSystem: false, trusted: true, osMajor: 15) == .none)
        #expect(MediaKeyPolicy.overlayHiding(hudEnabled: false, hideSystem: true, trusted: true, osMajor: 27) == .none)
    }

    /// With no top island on any display there is nowhere to show Island's HUD, so the macOS overlay stays (controller
    /// ruling, final review 2026-11-10): the setting counts only while a top island is shown somewhere.
    @Test func theSystemOverlayStaysWithNoTopIsland() {
        #expect(MediaKeyPolicy.hidesSystemOverlay(setting: true, topIslandShown: true))
        #expect(!MediaKeyPolicy.hidesSystemOverlay(setting: true, topIslandShown: false))
        #expect(!MediaKeyPolicy.hidesSystemOverlay(setting: false, topIslandShown: true))
        #expect(!MediaKeyPolicy.hidesSystemOverlay(setting: false, topIslandShown: false))
    }

    // MARK: Step math

    @Test func stepsBySixteenthsAndSixtyFourthsOnTheGrid() {
        #expect(MediaKeyStep.next(0.5, up: true, fine: false) == 0.5625)
        #expect(MediaKeyStep.next(0.5, up: false, fine: false) == 0.4375)
        #expect(MediaKeyStep.next(0.5, up: true, fine: true) == 0.515625)
        #expect(MediaKeyStep.next(0.5, up: false, fine: true) == 0.484375)
    }

    @Test func offGridLevelsMoveToTheNextGridPointInThatDirection() {
        #expect(MediaKeyStep.next(0.52, up: true, fine: false) == 0.5625)
        #expect(MediaKeyStep.next(0.52, up: false, fine: false) == 0.5)
    }

    @Test func levelsTheDeviceRoundedStillCountAsOnTheGrid() {
        // Read-backs measured on Isaac's Studio Display Speakers after setting 0.5625, 0.375 and 0.4375.
        #expect(MediaKeyStep.next(0.5595511, up: true, fine: false) == 0.625)
        #expect(MediaKeyStep.next(0.37720877, up: false, fine: false) == 0.3125)
        #expect(MediaKeyStep.next(0.37720877, up: true, fine: false) == 0.4375)
        #expect(MediaKeyStep.next(0.43747285, up: false, fine: false) == 0.375)
    }

    @Test func aRoundingDeviceCanStillBeTurnedAllTheWayUpAndDown() {
        var level = 0.0
        for press in 0..<16 { level = MediaKeyStep.next(level, up: true, fine: false) - (press.isMultiple(of: 2) ? 0.003 : 0) }
        #expect(level > 0.99)
        for press in 0..<16 { level = MediaKeyStep.next(level, up: false, fine: false) + (press.isMultiple(of: 2) ? 0.003 : 0) }
        #expect(level < 0.01)
    }

    @Test func clampsToZeroAndOne() {
        #expect(MediaKeyStep.next(1, up: true, fine: false) == 1)
        #expect(MediaKeyStep.next(0.98, up: true, fine: false) == 1)
        #expect(MediaKeyStep.next(0, up: false, fine: false) == 0)
        #expect(MediaKeyStep.next(0.02, up: false, fine: true) == 0.015625)
        #expect(MediaKeyStep.next(0.01, up: false, fine: true) == 0)
    }

    @Test func muteToggles() {
        #expect(MediaKeyStep.toggleMute(VolumeState(level: 0.5, muted: false)) == VolumeState(level: 0.5, muted: true))
        #expect(MediaKeyStep.toggleMute(VolumeState(level: 0.5, muted: true)) == VolumeState(level: 0.5, muted: false))
    }

    @Test func volumeKeysWhileMutedUnmuteFirst() {
        #expect(MediaKeyStep.volume(up: true, fine: false, from: VolumeState(level: 0.5, muted: true)) == VolumeState(level: 0.5625, muted: false))
        #expect(MediaKeyStep.volume(up: false, fine: false, from: VolumeState(level: 0.5, muted: true)) == VolumeState(level: 0.4375, muted: false))
        #expect(MediaKeyStep.volume(up: true, fine: true, from: VolumeState(level: 0.5, muted: false)) == VolumeState(level: 0.515625, muted: false))
    }

    // MARK: Presses (a press is never split, a failed action is never swallowed)

    func down(_ key: MediaKey, repeating: Bool = false) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: true, isRepeat: repeating) }
    func up(_ key: MediaKey) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: false, isRepeat: false) }

    @Test func aFailedActionPassesTheWholePressThrough() {
        var presses = MediaKeyPresses()
        #expect(presses.handle(down(.brightnessUp), fine: false, context: active) { _ in false } == false)
        #expect(presses.handle(up(.brightnessUp), fine: false, context: active) { _ in true } == false)
    }

    @Test func aConsumedDownConsumesItsUpEvenIfAvailabilityChanges() {
        var presses = MediaKeyPresses()
        var performed: [MediaKeyAction] = []
        #expect(presses.handle(down(.brightnessUp), fine: false, context: active) { performed.append($0); return true })
        let gone = MediaKeyContext(tapActive: true, volumeAvailable: true, brightnessAvailable: false)
        #expect(presses.handle(up(.brightnessUp), fine: false, context: gone) { _ in true })
        #expect(performed == [.brightness(up: true, fine: false)])
        // The press is over: a stray second up is not ours.
        #expect(presses.handle(up(.brightnessUp), fine: false, context: active) { _ in true } == false)
    }

    @Test func aPassedDownPassesItsUpEvenIfAvailabilityChanges() {
        var presses = MediaKeyPresses()
        let noVolume = MediaKeyContext(tapActive: true, volumeAvailable: false, brightnessAvailable: true)
        #expect(presses.handle(down(.volumeUp), fine: false, context: noVolume) { _ in true } == false)
        #expect(presses.handle(up(.volumeUp), fine: false, context: active) { _ in true } == false)
    }

    @Test func anUpWithoutItsDownPassesThrough() {
        var presses = MediaKeyPresses()
        #expect(presses.handle(up(.mute), fine: false, context: active) { _ in true } == false)
    }

    // MARK: Mixed setup (stress test 2026-11-11, Isaac 2026-11-11)

    @Test func everyKeyPassesThroughWithThePointerOnARailDisplay() {
        let onRail = MediaKeyContext(tapActive: true, volumeAvailable: true, brightnessAvailable: true, pointerOnTopIsland: false)
        for key in [MediaKey.volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown] {
            #expect(MediaKeyPolicy.decide(down(key), fine: false, context: onRail) == .passThrough)
        }
        #expect(MediaKeyPolicy.decide(down(.volumeUp), fine: false, context: active) == .consume(.volume(up: true, fine: false)))
    }

    @Test func aPressKeepsItsSideWhenThePointerCrossesDisplays() {
        let onRail = MediaKeyContext(tapActive: true, volumeAvailable: true, brightnessAvailable: true, pointerOnTopIsland: false)
        var presses = MediaKeyPresses()
        // Taken on the top island's display, released on the rail's: the up is still ours.
        #expect(presses.handle(down(.volumeUp), fine: false, context: active) { _ in true })
        #expect(presses.handle(up(.volumeUp), fine: false, context: onRail) { _ in true })
        // Passed through on the rail's display, released on the top island's: the up is the system's.
        #expect(presses.handle(down(.brightnessUp), fine: false, context: onRail) { _ in true } == false)
        #expect(presses.handle(up(.brightnessUp), fine: false, context: active) { _ in true } == false)
    }

    @Test func heldMuteRepeatsFollowTheFirstDown() {
        var presses = MediaKeyPresses()
        var count = 0
        #expect(presses.handle(down(.mute), fine: false, context: active) { _ in count += 1; return true })
        #expect(presses.handle(down(.mute, repeating: true), fine: false, context: active) { _ in count += 1; return true })
        #expect(count == 1)
        var fresh = MediaKeyPresses()
        #expect(fresh.handle(down(.mute, repeating: true), fine: false, context: active) { _ in true } == false)
    }

    @Test func aHeldVolumeKeyThatStartsFailingPassesFromThere() {
        var presses = MediaKeyPresses()
        #expect(presses.handle(down(.volumeUp), fine: false, context: active) { _ in true })
        #expect(presses.handle(down(.volumeUp, repeating: true), fine: false, context: active) { _ in false } == false)
        #expect(presses.handle(up(.volumeUp), fine: false, context: active) { _ in true } == false)
    }

    /// Measured 2026-11-06: the brightness keys arrive as plain key events (codes 144 and 145, or F15 and F14), not
    /// as media keys, so the tap never saw them and macOS showed its overlay beside Island's.
    @Test func brightnessKeysArriveAsKeyEvents() {
        #expect(MediaKeyEvent(keyCode: 144, isDown: true, isRepeat: false, commandOrControl: false)
            == MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: false))
        #expect(MediaKeyEvent(keyCode: 113, isDown: true, isRepeat: true, commandOrControl: false)
            == MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: true))
        #expect(MediaKeyEvent(keyCode: 145, isDown: false, isRepeat: false, commandOrControl: false)
            == MediaKeyEvent(key: .brightnessDown, isDown: false, isRepeat: false))
        #expect(MediaKeyEvent(keyCode: 107, isDown: true, isRepeat: false, commandOrControl: false)
            == MediaKeyEvent(key: .brightnessDown, isDown: true, isRepeat: false))
    }

    @Test func typingAndShortcutsAreNotBrightnessKeys() {
        #expect(MediaKeyEvent(keyCode: 0, isDown: true, isRepeat: false, commandOrControl: false) == nil)
        #expect(MediaKeyEvent(keyCode: 122, isDown: true, isRepeat: false, commandOrControl: false) == nil)
        // ⌘F14 is somebody's shortcut.
        #expect(MediaKeyEvent(keyCode: 107, isDown: true, isRepeat: false, commandOrControl: true) == nil)
    }
}
