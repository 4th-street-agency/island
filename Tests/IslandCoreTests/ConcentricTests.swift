import CoreGraphics
import Testing
@testable import IslandCore

/// Round 3 (Isaac 2026-10-01, "fix the artwork radii, doesn't nest properly"): a rounded element inside the island
/// uses the island corner radius it faces minus its inset from that edge, so both corners share a center.
@Suite struct ConcentricTests {
    let studio = IslandMetrics(menuBarHeight: 30)
    let macBook = IslandMetrics(menuBarHeight: 34, notch: CGSize(width: 185, height: 33.5))

    @Test func concentricRadiusIsTheOuterRadiusLessTheInset() {
        let big = CGSize(width: 100, height: 100)
        #expect(IslandMetrics.concentricRadius(outer: 32, inset: 16, size: big) == 16)
        #expect(IslandMetrics.concentricRadius(outer: 24, inset: 8, size: big) == 16)
        #expect(IslandMetrics.concentricRadius(outer: 6, inset: 8, size: big) == 0)
        // Never more than half the element's shorter side.
        #expect(IslandMetrics.concentricRadius(outer: 40, inset: 4, size: CGSize(width: 30, height: 20)) == 10)
    }

    @Test func floatingArtworkNestsInTheCapsuleEndAsACircle() {
        // A square inside a semicircular capsule end, inset evenly, is concentric only as a circle.
        let tile = studio.capsuleArtwork
        #expect(tile == IslandMetrics.ArtworkTile(leading: 3.5, top: 3.5, size: 17.5, radius: 8.75))
        #expect(tile.radius == tile.size / 2)
    }

    @Test func notchArtworkIsARoundedSquareConcentricAtTheBottomCorner() {
        let tile = macBook.capsuleArtwork
        #expect(tile == IslandMetrics.ArtworkTile(leading: 6, top: 3, size: 24.5, radius: 10.75))
        #expect(tile.radius < tile.size / 2)
        // Same center as the island's bottom-leading corner: equal leading and bottom insets, radius = outer - inset.
        let outer = macBook.corners(for: .compact).bottom
        let bottomInset = macBook.capsuleHeight - tile.top - tile.size
        #expect(bottomInset == tile.leading)
        #expect(tile.leading + tile.radius == outer)
    }

    @Test func panelCardsNestInThePanelsBottomCorners() {
        for metrics in [studio, macBook] {
            #expect(IslandMetrics.panelInset == 16)
            #expect(IslandMetrics.panelCardRadius == 16)
            #expect(IslandMetrics.panelCardRadius == metrics.corners(for: .expanded).bottom - IslandMetrics.panelInset)
        }
    }

    @Test func dropZoneTilesNestInTheDropZonesCorners() {
        #expect(IslandMetrics.dropZoneInset == 8)
        // Floating: top corners face the 16 pt top radius, bottom ones the 24 pt bottom radius.
        #expect(studio.dropZoneTileRadii == IslandCorners(top: 8, bottom: 16))
        // Notch style: the top is flush and the tiles start below the notch, so the top takes the bottom's value.
        #expect(macBook.dropZoneTileRadii == IslandCorners(top: 16, bottom: 16))
    }
}
