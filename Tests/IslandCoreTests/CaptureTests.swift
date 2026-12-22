import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Isaac's Studio Display (2560 x 1440 pt at 2x) as the main display, a 1x display to its left and one above it.
private let main = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 2)
private let left = CaptureDisplay(id: 2, frame: CGRect(x: -1920, y: 200, width: 1920, height: 1080), scale: 1)
private let above = CaptureDisplay(id: 3, frame: CGRect(x: 300, y: -900, width: 1440, height: 900), scale: 2)

@Suite struct CaptureGeometryTests {
    @Test func appKitPointsFlipIntoCoreGraphics() {
        #expect(CaptureGeometry.cgPoint(fromAppKit: CGPoint(x: 100, y: 1340), primaryHeight: 1440) == CGPoint(x: 100, y: 100))
        #expect(CaptureGeometry.cgRect(fromAppKit: CGRect(x: 0, y: 1340, width: 200, height: 100), primaryHeight: 1440)
                == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(CaptureGeometry.appKitRect(fromCG: CGRect(x: 0, y: 0, width: 200, height: 100), primaryHeight: 1440)
                == CGRect(x: 0, y: 1340, width: 200, height: 100))
    }

    @Test func aDisplayLeftOfTheMainOneHasNegativeCoordinates() {
        #expect(CaptureGeometry.display(containing: CGPoint(x: -10, y: 300), in: [main, left, above]) == left)
        #expect(CaptureGeometry.display(containing: CGPoint(x: 400, y: -10), in: [main, left, above]) == above)
        #expect(CaptureGeometry.display(containing: CGPoint(x: 10, y: 10), in: [main, left, above]) == main)
        #expect(CaptureGeometry.display(containing: CGPoint(x: -3000, y: 0), in: [main, left, above]) == nil)
    }

    @Test func pixelRectUsesTheDisplaysOwnScale() {
        let onMain = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(CaptureGeometry.pixelRect(onMain, on: main) == CGRect(x: 200, y: 200, width: 600, height: 400))
        let onLeft = CGRect(x: -1820, y: 300, width: 300, height: 200)
        #expect(CaptureGeometry.localRect(onLeft, on: left) == CGRect(x: 100, y: 100, width: 300, height: 200))
        #expect(CaptureGeometry.pixelRect(onLeft, on: left) == CGRect(x: 100, y: 100, width: 300, height: 200))
        let onAbove = CGRect(x: 310.5, y: -890, width: 100.25, height: 50)
        #expect(CaptureGeometry.pixelRect(onAbove, on: above) == CGRect(x: 21, y: 20, width: 201, height: 100))
    }

    @Test func aRectIsClampedToItsDisplay() {
        #expect(CaptureGeometry.clamp(CGRect(x: 2400, y: 100, width: 400, height: 100), to: main)
                == CGRect(x: 2400, y: 100, width: 160, height: 100))
        #expect(CaptureGeometry.clamp(CGRect(x: 3000, y: 100, width: 10, height: 10), to: main).isEmpty)
    }

    @Test func nudgingKeepsTheSizeAndStaysInside() {
        let rect = CGRect(x: 10, y: 10, width: 100, height: 50)
        #expect(CaptureGeometry.nudged(rect, dx: 1, dy: 0, within: main) == CGRect(x: 11, y: 10, width: 100, height: 50))
        #expect(CaptureGeometry.nudged(rect, dx: -20, dy: -20, within: main) == CGRect(x: 0, y: 0, width: 100, height: 50))
        #expect(CaptureGeometry.nudged(CGRect(x: 2500, y: 0, width: 50, height: 50), dx: 10, dy: 0, within: main)
                == CGRect(x: 2510, y: 0, width: 50, height: 50))
        #expect(CaptureGeometry.nudged(CGRect(x: 2500, y: 0, width: 50, height: 50), dx: 30, dy: 0, within: main)
                == CGRect(x: 2510, y: 0, width: 50, height: 50))
    }

    @Test func theFrontmostNormalWindowUnderThePointerIsPicked() {
        let windows = [
            CaptureWindowInfo(id: 9, frame: CGRect(x: 0, y: 0, width: 2560, height: 30), app: "Menu", layer: 24, ownerPID: 1),
            CaptureWindowInfo(id: 8, frame: CGRect(x: 100, y: 100, width: 400, height: 300), app: "Island", layer: 0, ownerPID: 42),
            CaptureWindowInfo(id: 7, frame: CGRect(x: 50, y: 50, width: 800, height: 600), app: "Safari", layer: 0, ownerPID: 2),
            CaptureWindowInfo(id: 6, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), app: "Finder", layer: 0, ownerPID: 3),
        ]
        // Island's own normal windows (Settings, the editor) can be picked like any app's (2026-11-17).
        #expect(CaptureGeometry.window(at: CGPoint(x: 150, y: 150), in: windows)?.id == 8)
        #expect(CaptureGeometry.window(at: CGPoint(x: 60, y: 60), in: windows)?.id == 7)
        #expect(CaptureGeometry.window(at: CGPoint(x: 10, y: 10), in: windows)?.id == 6)
        #expect(CaptureGeometry.window(at: CGPoint(x: 5000, y: 10), in: windows) == nil)
    }

    /// Island's chrome (the island, the rail, overlays, HUDs: every window above the normal layer) stays out of a
    /// capture; its normal windows, like Settings, are captured as any app's are (Isaac 2026-11-17).
    @Test func onlyIslandsChromeIsHiddenFromCaptures() {
        #expect(!CaptureGeometry.hidesOwnWindow(layer: 0))
        #expect(CaptureGeometry.hidesOwnWindow(layer: 3))
        #expect(CaptureGeometry.hidesOwnWindow(layer: 25))
        #expect(CaptureGeometry.hidesOwnWindow(layer: 1000))
    }
}

@Suite struct CaptureSelectionTests {
    let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)

    /// Aspect ratios go through a division, so compare to a thousandth of a point.
    func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.001 && abs(a.minY - b.minY) < 0.001 && abs(a.width - b.width) < 0.001
            && abs(a.height - b.height) < 0.001
    }

    @Test func draggingDrawsTheRectFromTheAnchor() {
        var selection = CaptureSelection(bounds: bounds)
        #expect(!selection.hasSelection)
        selection.begin(at: CGPoint(x: 100, y: 100))
        selection.drag(to: CGPoint(x: 400, y: 300))
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 300, height: 200))
        // Up and to the left of the anchor works too.
        selection.drag(to: CGPoint(x: 50, y: 20))
        #expect(selection.rect == CGRect(x: 50, y: 20, width: 50, height: 80))
    }

    @Test func theRectNeverLeavesItsDisplay() {
        var selection = CaptureSelection(bounds: bounds)
        selection.begin(at: CGPoint(x: 2500, y: 1400))
        selection.drag(to: CGPoint(x: 2700, y: 1600))
        #expect(selection.rect == CGRect(x: 2500, y: 1400, width: 60, height: 40))
    }

    @Test func shiftLocksTheAspectRatioItHadThen() {
        var selection = CaptureSelection(bounds: bounds)
        selection.begin(at: CGPoint(x: 100, y: 100))
        selection.drag(to: CGPoint(x: 260, y: 190))
        selection.setAspectLock(true)
        selection.drag(to: CGPoint(x: 420, y: 200))
        #expect(near(selection.rect, CGRect(x: 100, y: 100, width: 320, height: 180)))
        selection.setAspectLock(false)
        selection.drag(to: CGPoint(x: 420, y: 200))
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 320, height: 100))
    }

    @Test func aLockedAspectShrinksAtTheEdgeInsteadOfBreaking() {
        var selection = CaptureSelection(bounds: bounds)
        selection.begin(at: CGPoint(x: 2400, y: 100))
        selection.drag(to: CGPoint(x: 2480, y: 145))
        selection.setAspectLock(true)
        selection.drag(to: CGPoint(x: 3000, y: 400))
        #expect(near(selection.rect, CGRect(x: 2400, y: 100, width: 160, height: 90)))
    }

    @Test func holdingSpaceMovesTheSelectionInsteadOfResizingIt() {
        var selection = CaptureSelection(bounds: bounds)
        selection.begin(at: CGPoint(x: 100, y: 100))
        selection.drag(to: CGPoint(x: 300, y: 200))
        selection.setMoving(true)
        selection.drag(to: CGPoint(x: 350, y: 260))
        #expect(selection.rect == CGRect(x: 150, y: 160, width: 200, height: 100))
        // Moving stops at the edge without changing the size.
        selection.drag(to: CGPoint(x: 5000, y: 260))
        #expect(selection.rect == CGRect(x: 2360, y: 160, width: 200, height: 100))
        // Letting go of Space resizes from the moved anchor again.
        selection.setMoving(false)
        selection.drag(to: CGPoint(x: 2460, y: 300))
        #expect(selection.rect == CGRect(x: 2360, y: 160, width: 100, height: 140))
    }

    @Test func arrowKeysNudgeAWholeSelection() {
        var selection = CaptureSelection(bounds: bounds)
        selection.nudge(dx: 1, dy: 0)
        #expect(!selection.hasSelection)
        selection.begin(at: CGPoint(x: 100, y: 100))
        selection.drag(to: CGPoint(x: 200, y: 200))
        selection.nudge(dx: 10, dy: -10)
        #expect(selection.rect == CGRect(x: 110, y: 90, width: 100, height: 100))
    }

    @Test func aTinyDragIsAClick() {
        var selection = CaptureSelection(bounds: bounds)
        selection.begin(at: CGPoint(x: 100, y: 100))
        selection.drag(to: CGPoint(x: 103, y: 103))
        #expect(selection.release() == .click)
        selection.drag(to: CGPoint(x: 103, y: 110))
        #expect(selection.release() == .capture(CGRect(x: 100, y: 100, width: 3, height: 10)))
    }
}

@Suite struct CaptureRulesTests {
    let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-10-05 14:03:22 UTC.
    let date = Date(timeIntervalSince1970: 1_791_209_002)

    @Test func filesAreNamedByTheMoment() {
        #expect(CaptureNaming.savedName(at: date, calendar: utc) == "Island Screenshot 2026-10-05 at 14.03.22.png")
        #expect(CaptureNaming.trayName(at: date, calendar: utc) == "Island Capture 2026-10-05 at 14.03.22.png")
    }

    @Test func islandsOwnFilesAreNeverTakenForMacOSScreenshots() {
        #expect(!ScreenshotFiles.isScreenshot(filename: CaptureNaming.savedName(at: date, calendar: utc)))
        #expect(!ScreenshotFiles.isScreenshot(filename: CaptureNaming.trayName(at: date, calendar: utc)))
    }

    @Test func aSecondSaveInTheSameSecondGetsANumber() {
        let folder = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
        let name = "Island Screenshot 2026-10-05 at 14.03.22.png"
        let taken: Set<String> = [name, "Island Screenshot 2026-10-05 at 14.03.22 2.png"]
        let url = CaptureNaming.unique(name, in: folder) { taken.contains($0.lastPathComponent) }
        #expect(url.lastPathComponent == "Island Screenshot 2026-10-05 at 14.03.22 3.png")
        #expect(CaptureNaming.unique(name, in: folder) { _ in false }.lastPathComponent == name)
    }

    @Test func titlesAndDetails() {
        #expect(CaptureMode.area.title == "Area")
        #expect(CaptureMode.window(app: "Safari").title == "Window: Safari")
        #expect(CaptureMode.fullscreen.title == "Fullscreen")
        #expect(CaptureText.detail(size: CGSize(width: 1440, height: 900), copied: true, saved: false) == "1440 × 900 · Copied")
        #expect(CaptureText.detail(size: CGSize(width: 1440, height: 900), copied: true, saved: true) == "1440 × 900 · Saved")
        #expect(CaptureText.detail(size: CGSize(width: 1440.6, height: 899.5), copied: false, saved: false) == "1441 × 900")
    }

    @Test func theCardClosesOnItsOwnUnlessHovered() {
        var policy = CaptureCardPolicy(autoClose: 6)
        policy.opened(at: date)
        #expect(policy.closesAt == date + 6)
        #expect(!policy.shouldClose(at: date + 5.9))
        #expect(policy.shouldClose(at: date + 6))
        policy.hover(true, at: date + 3)
        #expect(policy.closesAt == nil)
        #expect(!policy.shouldClose(at: date + 60))
        policy.hover(false, at: date + 61)
        #expect(policy.closesAt == date + 63)
    }

    @Test func untilClosedNeverClosesOnItsOwn() {
        var policy = CaptureCardPolicy(autoClose: nil)
        policy.opened(at: date)
        #expect(policy.closesAt == nil)
        policy.hover(true, at: date)
        policy.hover(false, at: date + 1)
        #expect(policy.closesAt == nil)
    }

    @Test func aNewCaptureUnderThePointerStaysOpen() {
        var policy = CaptureCardPolicy(autoClose: 6)
        policy.opened(at: date, hovered: true)
        #expect(policy.isHovered)
        #expect(policy.closesAt == nil)
    }

    @Test func optionsDefaultToTheSpec() {
        let options = CaptureOptions()
        #expect(!options.freezeScreen && options.windowShadow && !options.hideDesktopIcons && options.copyAfterCapture)
        #expect(options.cardSeconds == 6)
        #expect(options.saveFolder == nil)
    }

    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

    @Test func theLastAreaIsStoredAndResolvedAgainstTheDisplays() throws {
        let area = CaptureArea(rect: CGRect(x: 100, y: 50, width: 300, height: 200), displayID: 7, displayFrame: screen)
        #expect(area.stored == "100.0,50.0,300.0,200.0,7,0.0,0.0,2560.0,1440.0")
        #expect(CaptureArea(stored: area.stored) == area)
        #expect(CaptureArea(stored: "") == nil)
        #expect(CaptureArea(stored: "1,2,3") == nil)
        // Saved before the display frame was stored: never retaken.
        #expect(CaptureArea(stored: "100.0,50.0,300.0,200.0,7") == nil)
        let display = CaptureDisplay(id: 7, frame: screen, scale: 2)
        #expect(area.resolve(in: [display]) == display)
    }

    @Test func aLastAreaOnAMissingDisplayIsNotRetaken() {
        let area = CaptureArea(rect: CGRect(x: 100, y: 50, width: 300, height: 200), displayID: 7, displayFrame: screen)
        let other = CaptureDisplay(id: 8, frame: screen, scale: 2)
        #expect(area.resolve(in: [other]) == nil)
        // Same display, rearranged so the area is no longer on it.
        let moved = CaptureDisplay(id: 7, frame: CGRect(x: 2560, y: 0, width: 1920, height: 1080), scale: 1)
        #expect(area.resolve(in: [moved]) == nil)
    }

    /// Final review #5: a display raised 200 pt in Arrangement still contains the old rect, but the rect now lands
    /// 200 pt lower on it. Any change to the display's frame falls back to Area mode.
    @Test func aLastAreaOnARearrangedOrResizedDisplayIsNotRetaken() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let area = CaptureArea(rect: CGRect(x: -1500, y: 100, width: 400, height: 300), displayID: 2, displayFrame: left)
        let raised = CaptureDisplay(id: 2, frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080), scale: 1)
        #expect(area.resolve(in: [raised]) == nil)
        let moreSpace = CaptureDisplay(id: 2, frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440), scale: 1)
        #expect(area.resolve(in: [moreSpace]) == nil)
        #expect(area.resolve(in: [CaptureDisplay(id: 2, frame: left, scale: 1)]) != nil)
    }
}

@Suite struct CaptureShortcutTests {
    @Test func theDefaultsAreOptionShiftThreeToSix() {
        let optionShift = CaptureShortcut.option | CaptureShortcut.shift
        #expect(CaptureShortcut.defaultFor(.fullscreen) == CaptureShortcut(keyCode: 0x14, modifiers: optionShift))
        #expect(CaptureShortcut.defaultFor(.area) == CaptureShortcut(keyCode: 0x15, modifiers: optionShift))
        #expect(CaptureShortcut.defaultFor(.menu) == CaptureShortcut(keyCode: 0x17, modifiers: optionShift))
        #expect(CaptureShortcut.defaultFor(.retake) == CaptureShortcut(keyCode: 0x16, modifiers: optionShift))
        #expect(CaptureAction.allCases.map { CaptureShortcut.defaultFor($0).display } == ["⌥⇧3", "⌥⇧4", "⌥⇧5", "⌥⇧6", "⌥⇧7", "⌥D"])
    }

    /// Live markup (Isaac 2026-12-21).
    @Test func liveMarkupIsOptionD() {
        let shortcut = CaptureShortcut.defaultFor(.markup)
        #expect(shortcut == CaptureShortcut(keyCode: 0x02, modifiers: CaptureShortcut.option))
        #expect(shortcut.stored == "2:2048")
        #expect(shortcut.display == "⌥D")
        #expect(CaptureAction.markup.title == "Live markup")
        #expect(CaptureAction.markup.tourText == "Draw on the screen while recording")
    }

    /// Outside a recording ⌥D types ∂ as always.
    @Test func markupIsOnlyBoundWhileRecording() {
        var bindings: [CaptureAction: CaptureShortcut] = [:]
        for action in CaptureAction.allCases { bindings[action] = CaptureShortcut.defaultFor(action) }
        var without = bindings
        without[.markup] = nil
        #expect(CaptureShortcut.active(bindings, recording: false) == without)
        #expect(CaptureShortcut.active(bindings, recording: true) == bindings)
        #expect(CaptureAction.allCases.filter(\.isRecordingOnly) == [.markup])
        bindings[.markup] = .bothCommand
        #expect(CaptureShortcut.active(bindings, recording: false) == without)
    }

    @Test func modifiersReadInTheMacOSOrder() {
        let all = CaptureShortcut.modifiers(command: true, shift: true, option: true, control: true)
        #expect(CaptureShortcut(keyCode: 0x00, modifiers: all).display == "⌃⌥⇧⌘A")
        #expect(CaptureShortcut(keyCode: 0x08, modifiers: CaptureShortcut.command).display == "⌘C")
    }

    @Test func shortcutsAreStoredAsText() {
        let shortcut = CaptureShortcut.defaultFor(.area)
        #expect(shortcut.stored == "21:2560")
        #expect(CaptureShortcut(stored: "21:2560") == shortcut)
        #expect(CaptureShortcut(stored: "") == nil)
        #expect(CaptureShortcut(stored: "garbage") == nil)
    }
}

/// The stress test's capture fixes.
@Suite struct CaptureStressTests {
    let main = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 2)

    /// Item 2: the tour lists every shortcut as currently bound, in the order they are numbered.
    @Test func theTourListsTheCurrentShortcuts() {
        var stored: [CaptureAction: String] = [:]
        for action in CaptureAction.allCases { stored[action] = CaptureShortcut.defaultFor(action).stored }
        stored[.retake] = ""
        stored[.area] = CaptureShortcut(keyCode: 0x15, modifiers: CaptureShortcut.control | CaptureShortcut.shift).stored
        let rows = CaptureShortcutGuide.rows { stored[$0] ?? "" }
        #expect(rows.map(\.keys) == ["⌥⇧3", "⌃⇧4", "⌥⇧5", "Off", "⌥⇧7", "⌥D"])
        #expect(rows.map(\.action) == [.fullscreen, .area, .menu, .retake, .record, .markup])
        #expect(rows.allSatisfy { !$0.text.isEmpty && !$0.text.contains("\u{2014}") && !$0.text.contains("\u{2013}") })
        #expect(CaptureAction.record.tourText.lowercased().contains("record"))
    }

    /// Item 2: a shortcut that could not be registered is named once, not on every settings change.
    @Test func aTakenShortcutIsNamedOnce() {
        let area = CaptureShortcut.defaultFor(.area)
        let record = CaptureShortcut.defaultFor(.record)
        let bindings: [CaptureAction: CaptureShortcut] = [.area: area, .record: record]
        var notice = CaptureShortcutNotice()
        let first = notice.announce(failed: [.area], bindings: bindings)
        #expect(first?.title == "⌥⇧4 is in use")
        #expect(first?.subtitle == "Pick another in Settings, Capture")
        #expect(notice.announce(failed: [.area], bindings: bindings) == nil)
        let both = notice.announce(failed: [.area, .record], bindings: bindings)
        #expect(both?.title == "⌥⇧7 is in use")
        // Bound to something else that fails too: named again.
        let other = CaptureShortcut(keyCode: 0x0F, modifiers: CaptureShortcut.option)
        #expect(notice.announce(failed: [.area], bindings: [.area: other])?.title == "⌥R is in use")
        var fresh = CaptureShortcutNotice()
        #expect(fresh.announce(failed: [.area, .record], bindings: bindings)?.title == "⌥⇧4 and ⌥⇧7 are in use")
        #expect(fresh.announce(failed: [], bindings: bindings) == nil)
    }

    /// Live markup's shortcut is let go when a recording stops; its warning must still be there to read (2026-12-22).
    @Test func aRecordingOnlyShortcutsFailureOutlivesTheRecording() {
        let all = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map { ($0, CaptureShortcut.defaultFor($0)) })
        let idle = CaptureShortcut.active(all, recording: false)
        var failures = RecordingShortcutFailures()
        #expect(failures.shown(failed: [.area], active: idle, bindings: all) == [.area])
        #expect(failures.shown(failed: [.markup], active: all, bindings: all) == [.markup])
        #expect(failures.shown(failed: [], active: idle, bindings: all) == [.markup])
        #expect(failures.shown(failed: [.area], active: idle, bindings: all) == [.area, .markup])
        // A later registration works.
        #expect(failures.shown(failed: [], active: all, bindings: all) == [])
        #expect(failures.shown(failed: [], active: idle, bindings: all) == [])
        // Or it is bound to something else, or switched off.
        for changed in [CaptureShortcut(keyCode: 0x0F, modifiers: CaptureShortcut.option), nil] {
            _ = failures.shown(failed: [.markup], active: all, bindings: all)
            var bindings = all
            bindings[.markup] = changed
            #expect(failures.shown(failed: [], active: idle, bindings: bindings) == [])
            #expect(failures.shown(failed: [], active: idle, bindings: all) == [])
        }
    }

    /// Item 3: the card's thumbnail is decoded at the card's size, never the capture's.
    @Test func theThumbnailFitsTheCard() {
        let card = CGSize(width: 150, height: 96)
        #expect(CaptureGeometry.thumbnailPixels(for: CGSize(width: 15360, height: 8640), fitting: card, scale: 2)
                == CGSize(width: 300, height: 169))
        #expect(CaptureGeometry.thumbnailPixels(for: CGSize(width: 400, height: 1600), fitting: card, scale: 2)
                == CGSize(width: 48, height: 192))
        #expect(CaptureGeometry.thumbnailPixels(for: CGSize(width: 100, height: 50), fitting: card, scale: 2)
                == CGSize(width: 100, height: 50))
        #expect(CaptureGeometry.thumbnailMaxPixel(fitting: card, scale: 2) == 300)
    }
}
