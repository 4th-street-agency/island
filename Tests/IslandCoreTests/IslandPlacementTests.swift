import Testing
@testable import IslandCore

/// Edge Rail step 2: where the island sits on each display (2026-11-10).
@Suite struct IslandPlacementTests {
    @Test func aBuiltInDisplayWithACameraCutoutStartsAtTheEdge() {
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 59) == .rightEdge)
    }

    @Test func notchesExternalDisplaysAndPlainScreensStartAtTheTop() {
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 185) == .top)
        #expect(IslandPlacement.default(isBuiltIn: false, cameraGap: 59) == .top)
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: nil) == .top)
    }

    @Test func hasNativeIslandIsABuiltInDisplayWithACameraGapUnderTheLimit() {
        #expect(IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: 59))
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: 185))
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: IslandPlacement.nativeIslandGapLimit))
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: false, cameraGap: 59))
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: nil))
    }

    /// Ledger Task 1 minor: a gap of zero or less is not a camera housing, so it is not a native island.
    @Test func aCameraGapOfZeroOrLessIsNotANativeIsland() {
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: 0))
        #expect(!IslandPlacement.hasNativeIsland(isBuiltIn: true, cameraGap: -12))
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 0) == .top)
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: -12) == .top)
    }

    @Test func storedChoicesRoundTripAndWinOverTheDefault() {
        let stored = PlacementStore.setting(.top, for: "A-1", in: PlacementStore.setting(.rightEdge, for: "B-2", in: ""))
        #expect(PlacementStore.decode(stored) == ["A-1": .top, "B-2": .rightEdge])
        #expect(PlacementStore.placement(for: "A-1", stored: stored, isBuiltIn: true, cameraGap: 59) == .top)
        #expect(PlacementStore.placement(for: "C-3", stored: stored, isBuiltIn: true, cameraGap: 59) == .rightEdge)
    }

    @Test func damagedStoredTextFallsBackToTheDefault() {
        #expect(PlacementStore.decode("garbage,=right,X=sideways") == [:])
    }

    @Test func encodingIsSortedSoTheStringIsStable() {
        #expect(PlacementStore.encode(["B": .top, "A": .rightEdge]) == "A=right,B=top")
    }
}

/// Rail drag (Isaac 2026-11-11): the rail moves to either edge of its screen, at any height.
@Suite struct EdgePlacementTests {
    @Test func leftEdgeRoundTripsThroughTheStore() {
        #expect(IslandPlacement(rawValue: "left") == .leftEdge)
        let stored = PlacementStore.setting(.leftEdge, for: "A-1", in: PlacementStore.setting(.rightEdge, for: "B-2", in: ""))
        #expect(stored == "A-1=left,B-2=right")
        #expect(PlacementStore.decode(stored) == ["A-1": .leftEdge, "B-2": .rightEdge])
        #expect(PlacementStore.placement(for: "A-1", stored: stored, isBuiltIn: false, cameraGap: nil) == .leftEdge)
    }

    @Test func defaultsAreUnchangedByTheLeftEdge() {
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 59) == .rightEdge)
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 185) == .top)
        #expect(IslandPlacement.default(isBuiltIn: false, cameraGap: 59) == .top)
        #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: nil) == .top)
    }

    @Test func eachEdgePlacementNamesItsSide() {
        #expect(IslandPlacement.top.edgeSide == nil)
        #expect(IslandPlacement.leftEdge.edgeSide == .left)
        #expect(IslandPlacement.rightEdge.edgeSide == .right)
        #expect(IslandPlacement(edge: .left) == .leftEdge)
        #expect(IslandPlacement(edge: .right) == .rightEdge)
    }
}

/// `island.edgeAnchors`: the handle's height on each display, a 0 to 1 fraction of the visible frame (Isaac 2026-11-11).
@Suite struct EdgeAnchorStoreTests {
    @Test func decodesAndEncodesStably() {
        #expect(EdgeAnchorStore.decode("B-2=0.25,A-1=0.42") == ["A-1": 0.42, "B-2": 0.25])
        #expect(EdgeAnchorStore.encode(["B-2": 0.25, "A-1": 0.42]) == "A-1=0.42,B-2=0.25")
        #expect(EdgeAnchorStore.encode([:]) == "")
        // Long fractions from a pointer are kept to four places, so the string stays short and stable.
        #expect(EdgeAnchorStore.encode(["A": 0.123456789]) == "A=0.1235")
    }

    @Test func damagedEntriesAreDropped() {
        #expect(EdgeAnchorStore.decode("garbage,=0.3,X=high,Y=,Z=nan,W=0.6") == ["W": 0.6])
        #expect(EdgeAnchorStore.decode("") == [:])
    }

    @Test func theDefaultIsTheMiddle() {
        #expect(EdgeAnchorStore.defaultAnchor == 0.5)
        #expect(EdgeAnchorStore.anchor(for: "A", stored: "") == 0.5)
        #expect(EdgeAnchorStore.anchor(for: "A", stored: "B=0.2") == 0.5)
        #expect(EdgeAnchorStore.anchor(for: "B", stored: "B=0.2") == 0.2)
    }

    @Test func fractionsAreClampedToZeroThroughOne() {
        #expect(EdgeAnchorStore.decode("A=1.7,B=-0.4") == ["A": 1, "B": 0])
        #expect(EdgeAnchorStore.setting(1.5, for: "A", in: "") == "A=1.0")
        #expect(EdgeAnchorStore.setting(-2, for: "A", in: "") == "A=0.0")
    }

    /// Non-finite values never reach the store or come out of it (stress test of main, 2026-11-11).
    @Test func nonFiniteFractionsAreTheMiddle() {
        #expect(EdgeAnchorStore.decode("A=nan,B=inf,C=-inf,D=infinity,E=0.4") == ["E": 0.4])
        #expect(EdgeAnchorStore.anchor(for: "B", stored: "B=inf") == 0.5)
        #expect(EdgeAnchorStore.setting(.nan, for: "A", in: "") == "A=0.5")
        #expect(EdgeAnchorStore.setting(.infinity, for: "A", in: "") == "A=0.5")
        #expect(EdgeAnchorStore.setting(-.infinity, for: "A", in: "") == "A=0.5")
        #expect(EdgeAnchorStore.encode(["A": .nan, "B": .infinity]) == "A=0.5,B=0.5")
    }

    @Test func settingOneDisplayKeepsTheOthers() {
        let stored = EdgeAnchorStore.setting(0.3, for: "A", in: "B=0.7")
        #expect(stored == "A=0.3,B=0.7")
        #expect(EdgeAnchorStore.setting(0.5, for: "B", in: stored) == "A=0.3,B=0.5")
    }
}
