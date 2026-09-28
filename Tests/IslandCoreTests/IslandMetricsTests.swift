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

    @Test func peekAndExpandedUseTallerBottomCorners() {
        #expect(studio.size(for: .peek) == CGSize(width: 240, height: 44))
        #expect(studio.corners(for: .peek) == IslandCorners(top: 12, bottom: 18))
        #expect(studio.size(for: .expanded) == CGSize(width: 420, height: 224))
        #expect(studio.corners(for: .expanded) == IslandCorners(top: 22, bottom: 32))
    }

    @Test func dropZoneIsTwoTargetsWide() {
        #expect(studio.size(for: .dropZone) == CGSize(width: 360, height: 88))
        #expect(studio.corners(for: .dropZone) == IslandCorners(top: 16, bottom: 24))
    }

    @Test func notchedScreenWrapsTheNotch() {
        let macBook = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))
        #expect(macBook.topInset == 0)
        #expect(macBook.size(for: .idle) == CGSize(width: 185, height: 32))
        #expect(macBook.size(for: .compact).width == 273)
        #expect(macBook.corners(for: .compact).top == 4)
    }

    @Test func islandIsCenteredAtTheTopOfTheCanvas() {
        let frame = studio.frameInCanvas(for: .expanded)
        #expect(frame.midX == 320)
        #expect(frame.minY == 2.5)
    }

    @Test func everyShapeLeavesRoomForItsShadow() {
        for kind in IslandShapeKind.allCases {
            #expect(studio.frameInCanvas(for: kind).maxY + 40 <= IslandMetrics.canvas.height)
        }
    }

    @Test func autoHiddenMenuBarStillGetsAUsableCapsule() {
        #expect(IslandMetrics(menuBarHeight: 0).capsuleHeight == 20)
    }
}
