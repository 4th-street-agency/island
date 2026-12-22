import CoreGraphics
import Testing
@testable import IslandCore

@Suite struct IslandMetricsTests {
    let studio = IslandMetrics(menuBarHeight: 30)

    @Test func compactMatchesTheMeasuredAlcoveCapsule() {
        #expect(studio.size(for: .compact) == CGSize(width: 136, height: 24.5))
        #expect(studio.topInset == 2.5)
    }

    @Test func capsuleStatesAreFullyRounded() {
        for kind in [IslandShapeKind.idle, .compact, .compactWide] {
            #expect(studio.corners(for: kind) == IslandCorners(top: 12.25, bottom: 12.25))
        }
    }

    /// Round 2 (Isaac 2026-10-01): notifications are one-line extended pills, not drop-downs.
    @Test func peekIsAnExtendedPillAtCapsuleHeight() {
        #expect(studio.size(for: .peek) == CGSize(width: 320, height: 24.5))
        #expect(studio.corners(for: .peek) == IslandCorners(top: 12.25, bottom: 12.25))
        let notched = IslandMetrics(menuBarHeight: 34, notch: CGSize(width: 185, height: 33.5))
        // 150 pt ears (round 4) so titles such as "Claude needs you" fit beside the notch.
        #expect(notched.size(for: .peek) == CGSize(width: 185 + 300, height: 33.5))
        #expect(notched.corners(for: .peek) == IslandCorners(top: 0, bottom: 16.75, topFlare: 6))
        #expect(notched.contentTopInset(for: .peek) == 0)
    }

    @Test func expandedUsesTallerBottomCorners() {
        #expect(studio.size(for: .expanded) == CGSize(width: 580, height: 204))
        #expect(studio.corners(for: .expanded) == IslandCorners(top: 22, bottom: 32))
    }

    @Test func theCardGrowsForTallContentAndNeverShrinks() {
        var metrics = studio
        #expect(metrics.size(for: .captureCard).height == 124)
        metrics.cardContentHeight = 100
        #expect(metrics.size(for: .captureCard).height == 124)
        metrics.cardContentHeight = 150.2
        #expect(metrics.size(for: .captureCard) == CGSize(width: 360, height: 151))
        #expect(metrics.size(for: .expanded) == studio.size(for: .expanded))
        metrics.cardContentHeight = 900
        #expect(metrics.size(for: .captureCard).height == IslandMetrics.cardMaxHeight)
    }

    @Test func canvasIsWideEnoughForTheExpandedPanelAndItsShadow() {
        #expect(IslandMetrics.canvas == CGSize(width: 720, height: 360))
        let frame = studio.frameInCanvas(for: .expanded)
        #expect(frame.minX >= 40)
        #expect(frame.maxX + 40 <= IslandMetrics.canvas.width)
    }

    @Test func dropZoneIsTwoTargetsWide() {
        #expect(studio.size(for: .dropZone) == CGSize(width: 360, height: 88))
        #expect(studio.corners(for: .dropZone) == IslandCorners(top: 16, bottom: 24))
    }

    /// The camera gap is the top edge minus the two menu bar areas beside it. A screen that reports no top inset, or
    /// areas that leave no gap, has no notch (verify follow up to loop/island/2026-12-03).
    @Test func cameraGapIsOnlyAPositiveWidthUnderATopInset() {
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 32, leftWidth: 662, rightWidth: 665) == 185)
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 0, leftWidth: 662, rightWidth: 665) == nil)
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 32, leftWidth: 756, rightWidth: 756) == nil)
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 32, leftWidth: 800, rightWidth: 800) == nil)
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 32, leftWidth: nil, rightWidth: 665) == nil)
        #expect(IslandMetrics.cameraGap(screenWidth: 1512, topInset: 32, leftWidth: 662, rightWidth: nil) == nil)
    }

    @Test func notchedScreenWrapsTheNotch() {
        let macBook = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))
        #expect(macBook.topInset == 0)
        #expect(macBook.isNotchStyle)
        #expect(macBook.size(for: .idle) == CGSize(width: 185, height: 32))
        #expect(macBook.size(for: .compact).width == 345)
    }

    @Test func notchedCornersFlareInsteadOfRounding() {
        let macBook = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))
        for kind in IslandShapeKind.allCases {
            let corners = macBook.corners(for: kind)
            #expect(corners.top == 0)
            #expect(corners.topFlare == 6)
        }
    }

    @Test func floatingCornersHaveNoTopFlare() {
        #expect(!studio.isNotchStyle)
        for kind in IslandShapeKind.allCases {
            #expect(studio.corners(for: kind).topFlare == 0)
        }
    }

    @Test func islandIsCenteredAtTheTopOfTheCanvas() {
        let frame = studio.frameInCanvas(for: .expanded)
        #expect(frame.midX == 360)
        #expect(frame.minY == 2.5)
    }

    @Test func everyShapeLeavesRoomForItsShadow() {
        for kind in IslandShapeKind.allCases {
            #expect(studio.frameInCanvas(for: kind).maxY + 40 <= IslandMetrics.canvas.height)
        }
    }

    @Test func panelHeaderIsTheTopStripOfTheExpandedPanel() {
        let frame = studio.frameInCanvas(for: .expanded)
        #expect(studio.isInPanelHeader(CGPoint(x: frame.midX, y: frame.minY + 1)))
        #expect(studio.isInPanelHeader(CGPoint(x: frame.minX + 1, y: frame.minY + IslandMetrics.panelHeaderHeight - 1)))
        #expect(!studio.isInPanelHeader(CGPoint(x: frame.midX, y: frame.minY + IslandMetrics.panelHeaderHeight + 1)))
        #expect(!studio.isInPanelHeader(CGPoint(x: frame.minX - 1, y: frame.minY + 1)))
        #expect(!studio.isInPanelHeader(CGPoint(x: frame.midX, y: frame.maxY - 1)))
    }

    // MARK: Notch style keeps content out of the notch (Isaac's report 2026-10-01)

    let macBook = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))
    /// This Mac's real built-in display: 185 x 33.5 pt notch.
    let realNotch = IslandMetrics(menuBarHeight: 34, notch: CGSize(width: 185, height: 33.5))

    @Test func notchBandIsTheCenteredNotchInIslandCoordinates() {
        #expect(macBook.notchBand(for: .idle) == CGRect(x: 0, y: 0, width: 185, height: 32))
        #expect(macBook.notchBand(for: .compact) == CGRect(x: 80, y: 0, width: 185, height: 32))
        #expect(macBook.notchBand(for: .compactWide) == CGRect(x: 100, y: 0, width: 185, height: 32))
        #expect(macBook.notchBand(for: .peek) == CGRect(x: 150, y: 0, width: 185, height: 32))
        #expect(macBook.notchBand(for: .expanded) == CGRect(x: 197.5, y: 0, width: 185, height: 32))
        #expect(macBook.notchBand(for: .dropZone) == CGRect(x: 88, y: 0, width: 185, height: 32))
        #expect(realNotch.notchBand(for: .compact) == CGRect(x: 80, y: 0, width: 185, height: 33.5))
    }

    @Test func floatingIslandHasNoNotchBand() {
        for kind in IslandShapeKind.allCases {
            #expect(studio.notchBand(for: kind) == nil)
        }
    }

    @Test func notchBandAlwaysLiesInsideTheShape() {
        for metrics in [macBook, realNotch] {
            for kind in IslandShapeKind.allCases {
                let shape = CGRect(origin: .zero, size: metrics.size(for: kind))
                let band = try! #require(metrics.notchBand(for: kind))
                #expect(shape.contains(band))
                #expect(band.midX == shape.midX)
            }
        }
    }

    @Test func tallShapesStartTheirContentBelowTheNotch() {
        #expect(macBook.contentTopInset(for: .expanded) == 32)
        #expect(macBook.contentTopInset(for: .dropZone) == 32)
        #expect(realNotch.contentTopInset(for: .expanded) == 33.5)
        for kind in [IslandShapeKind.idle, .compact, .compactWide, .peek] {
            #expect(macBook.contentTopInset(for: kind) == 0)
        }
        for kind in IslandShapeKind.allCases {
            #expect(studio.contentTopInset(for: kind) == 0)
        }
    }

    /// Fix round 1 ruling: below the notch, a tall shape's content area is exactly the floating shape's height for
    /// the same menu bar (drop zone round(capsule x 3.6), expanded 204). The peek is a capsule since round 2.
    @Test func tallNotchShapesAreTheFloatingSizePlusTheNotch() {
        let onThirty = IslandMetrics(menuBarHeight: 30, notch: CGSize(width: 185, height: 32))
        #expect(onThirty.size(for: .expanded) == CGSize(width: 580, height: 204 + 32))
        #expect(onThirty.size(for: .dropZone) == CGSize(width: 361, height: 88 + 32))
        // This Mac: 34 pt menu bar, so the floating capsule would be 28.5 (drop zone 103).
        #expect(realNotch.size(for: .expanded) == CGSize(width: 580, height: 204 + 33.5))
        #expect(realNotch.size(for: .dropZone) == CGSize(width: 361, height: 103 + 33.5))
    }

    @Test func notchCapsulesHaveEarsBesideTheNotch() {
        #expect(macBook.size(for: .idle) == CGSize(width: 185, height: 32))
        // 80 pt ears for compact, so "Break in 12" or "Needs you" fits beside the notch; 100 pt for compactWide.
        #expect(macBook.size(for: .compact) == CGSize(width: 185 + 160, height: 32))
        #expect(macBook.size(for: .compactWide) == CGSize(width: 185 + 200, height: 32))
    }

    @Test func floatingSizesAreUnchanged() {
        #expect(studio.size(for: .idle) == CGSize(width: 84, height: 24.5))
        #expect(studio.size(for: .compact) == CGSize(width: 136, height: 24.5))
        #expect(studio.size(for: .compactWide) == CGSize(width: 220, height: 24.5))
        #expect(studio.size(for: .expanded) == CGSize(width: 580, height: 204))
        #expect(studio.size(for: .dropZone) == CGSize(width: 360, height: 88))
    }

    @Test func everyShapeInEveryStyleLeavesRoomForItsShadow() {
        for metrics in [studio, macBook, realNotch] {
            for kind in IslandShapeKind.allCases {
                let frame = metrics.frameInCanvas(for: kind)
                #expect(frame.minX >= 40)
                #expect(frame.maxX + 40 <= IslandMetrics.canvas.width)
                #expect(frame.maxY + 40 <= IslandMetrics.canvas.height)
            }
        }
    }

    @Test func notchPanelHeaderSitsBelowTheNotchAndStillClosesOnSwipeUp() {
        let frame = macBook.frameInCanvas(for: .expanded)
        let headerBottom = frame.minY + 32 + IslandMetrics.panelHeaderHeight
        #expect(macBook.isInPanelHeader(CGPoint(x: frame.midX, y: frame.minY + 1)))
        #expect(macBook.isInPanelHeader(CGPoint(x: frame.minX + 1, y: headerBottom - 1)))
        #expect(!macBook.isInPanelHeader(CGPoint(x: frame.midX, y: headerBottom + 1)))
    }

    @Test func autoHiddenMenuBarStillGetsAUsableCapsule() {
        #expect(IslandMetrics(menuBarHeight: 0).capsuleHeight == 20)
    }
}

/// Isaac 2026-10-02: the floating peek pill was wider than its text, leaving space on the right. It now fits its
/// content, from the idle island's width up to the old 320. The notch peek keeps its fixed ears.
@Suite struct PeekWidthTests {
    let studio = IslandMetrics(menuBarHeight: 30)

    @Test func theFloatingPeekFitsItsContentBetweenTheCapsuleAndTheOldWidth() {
        #expect(IslandMetrics.floatingPeekWidth(content: 210) == 210)
        #expect(IslandMetrics.floatingPeekWidth(content: 209.2) == 210)
        #expect(IslandMetrics.floatingPeekWidth(content: 106) == 106)
        #expect(IslandMetrics.floatingPeekWidth(content: 60) == 84)
        #expect(IslandMetrics.floatingPeekWidth(content: 900) == 320)
    }

    @Test func theShapeUsesTheContentWidthWhenItIsKnown() {
        var metrics = studio
        #expect(metrics.size(for: .peek).width == 320)
        metrics.peekContentWidth = 180
        #expect(metrics.size(for: .peek) == CGSize(width: 180, height: 24.5))
        // The child circle hangs off the narrower pill's right edge.
        let island = metrics.frameInCanvas(for: .peek)
        #expect(metrics.childFrameInCanvas(for: .peek)?.minX == island.maxX + IslandMetrics.childGap)
        // Other shapes are untouched.
        #expect(metrics.size(for: .compact).width == 136)
    }

    @Test func theNotchPeekKeepsItsEars() {
        var notched = IslandMetrics(menuBarHeight: 33.5, notch: CGSize(width: 185, height: 33.5))
        notched.peekContentWidth = 150
        #expect(notched.size(for: .peek) == CGSize(width: 185 + 300, height: 33.5))
    }
}

/// Capture card (2026-10-05): 360 by 124 floating; below the notch in notch style, like the panel.
@Suite struct CaptureCardShapeTests {
    let studio = IslandMetrics(menuBarHeight: 30)
    let macBook = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))

    @Test func theCaptureCardIsACardBelowTheNotch() {
        #expect(studio.size(for: .captureCard) == CGSize(width: 360, height: 124))
        #expect(studio.corners(for: .captureCard) == IslandCorners(top: 22, bottom: 22))
        #expect(macBook.size(for: .captureCard) == CGSize(width: 360, height: 124 + 32))
        #expect(macBook.contentTopInset(for: .captureCard) == 32)
        #expect(studio.childFrameInCanvas(for: .captureCard) == nil)
    }

    @Test func theCaptureCardOpensAndClosesLikeAPeek() {
        #expect(IslandMotion.spring(from: .idle, to: .captureCard) == IslandMotion.peekOpen)
        #expect(IslandMotion.spring(from: .captureCard, to: .compact) == IslandMotion.peekClose)
    }

    /// Stress test (2026-10-30): on the notched display a full screen window sits below the notch, so it is the
    /// screen's height less the safe area, and the exact match missed it.
    @Test func aFullScreenWindowBelowTheNotchFillsTheScreen() {
        let laptop = CGSize(width: 1512, height: 982)
        #expect(FullScreenMatch.fills(window: laptop, screen: laptop, topInset: 32))
        #expect(FullScreenMatch.fills(window: CGSize(width: 1512, height: 950), screen: laptop, topInset: 32))
        #expect(FullScreenMatch.fills(window: CGSize(width: 1512, height: 949), screen: laptop, topInset: 32.5))
        #expect(!FullScreenMatch.fills(window: CGSize(width: 1512, height: 950), screen: laptop, topInset: 0))
        // A maximized window (below the menu bar, above the Dock) is not full screen.
        #expect(!FullScreenMatch.fills(window: CGSize(width: 1512, height: 875), screen: laptop, topInset: 32))
        let studio = CGSize(width: 2560, height: 1440)
        #expect(FullScreenMatch.fills(window: studio, screen: studio, topInset: 0))
        #expect(!FullScreenMatch.fills(window: CGSize(width: 2560, height: 1415), screen: studio, topInset: 0))
    }

    /// 2026-11-03: with the Dock hidden, a window filling the MacBook's desktop (below the menu bar, to the bottom) is
    /// the size of a full screen window below the notch, so the island hid on the desktop. The display's current
    /// Space decides instead: type 4 is a full screen app's, 0 a desktop.
    @Test func theCurrentSpaceSaysWhetherADisplayIsFullScreen() {
        let spaces = FullScreenMatch.currentSpaces([
            ["Display Identifier": "37d8832a-2d66-02ca-b9f7-8f30a301b230",
             "Current Space": ["ManagedSpaceID": 302, "type": 4]],
            ["Display Identifier": "AAAA-BBBB", "Current Space": ["ManagedSpaceID": 1, "type": 0]],
            ["Display Identifier": "NO-CURRENT"],
        ])
        #expect(spaces == ["37D8832A-2D66-02CA-B9F7-8F30A301B230": true, "AAAA-BBBB": false])
    }

    @Test func aWindowTheScreensSizeOnADesktopIsNotFullScreen() {
        // A filled window on a desktop Space.
        #expect(!FullScreenMatch.isFullScreen(spaceIsFullScreen: false, sharedSpaces: false, windowFills: true))
        // A full screen app's Space, whatever its windows measure (Split View).
        #expect(FullScreenMatch.isFullScreen(spaceIsFullScreen: true, sharedSpaces: false, windowFills: false))
        // Displays sharing one set of Spaces: the Space is the same everywhere, so the size says which display.
        #expect(FullScreenMatch.isFullScreen(spaceIsFullScreen: true, sharedSpaces: true, windowFills: true))
        #expect(!FullScreenMatch.isFullScreen(spaceIsFullScreen: true, sharedSpaces: true, windowFills: false))
        // No Space known for the display: the size decides, as before.
        #expect(FullScreenMatch.isFullScreen(spaceIsFullScreen: nil, sharedSpaces: false, windowFills: true))
        #expect(!FullScreenMatch.isFullScreen(spaceIsFullScreen: nil, sharedSpaces: false, windowFills: false))
    }

    /// Isaac 2026-11-03: a full screen app left on the MacBook paused breaks while he worked on the LG. Breaks pause
    /// only when the app in front is the full screen one, so its window must fill that display too.
    @Test func breaksPauseOnlyForTheFullScreenAppInFront() {
        // Another app is full screen on this display; the app in front is elsewhere.
        #expect(!FullScreenMatch.frontmostIsFullScreen(spaceIsFullScreen: true, sharedSpaces: false, windowFills: false))
        #expect(FullScreenMatch.frontmostIsFullScreen(spaceIsFullScreen: true, sharedSpaces: false, windowFills: true))
        // A window filling a desktop is still not full screen.
        #expect(!FullScreenMatch.frontmostIsFullScreen(spaceIsFullScreen: false, sharedSpaces: false, windowFills: true))
        #expect(FullScreenMatch.frontmostIsFullScreen(spaceIsFullScreen: nil, sharedSpaces: false, windowFills: true))
    }
}
