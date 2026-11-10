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
