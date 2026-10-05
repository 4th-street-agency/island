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

    @Test func theMagnifierSourceStaysInsideTheDisplay() {
        #expect(CaptureGeometry.magnifierSource(around: CGPoint(x: 100, y: 100), on: main, side: 15)
                == CGRect(x: 92.5, y: 92.5, width: 15, height: 15))
        #expect(CaptureGeometry.magnifierSource(around: CGPoint(x: 2, y: 2), on: main, side: 15)
                == CGRect(x: 0, y: 0, width: 15, height: 15))
        #expect(CaptureGeometry.magnifierSource(around: CGPoint(x: -1, y: 1279), on: left, side: 15)
                == CGRect(x: 1905, y: 1065, width: 15, height: 15))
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
