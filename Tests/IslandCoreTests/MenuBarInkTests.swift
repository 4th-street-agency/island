import Foundation
import Testing
@testable import IslandCore

@Suite struct MenuBarInkTests {
    /// The tints activities send today: breaks, capture, recording, agents, downloads, the welcome sun, the dimmed
    /// break clock and the battery levels.
    static let tints = ["#FF9F0A", "#64D2FF", "#FF453A", "#FF5FA2", "#34C759", "#30D158", "#FFD60A", "#8E8E93"]

    @Test func noTintFollowsTheMenuBarLikeTheOtherItems() {
        // Nil means the menu bar's own label colour: dark on a light bar, light on a dark one (Isaac 2026-12-30:
        // the white "6m" all but vanished on a light bar).
        #expect(MenuBarInk.tintHex(nil, bar: .light) == nil)
        #expect(MenuBarInk.tintHex(nil, bar: .dark) == nil)
        #expect(MenuBarInk.tintHex("not a colour", bar: .light) == nil)
    }

    @Test func everyTintReadsOnBothBars() {
        for tint in Self.tints {
            for bar in [MenuBarInk.Bar.light, .dark] {
                guard let ink = MenuBarInk.tintHex(tint, bar: bar) else { continue }
                #expect(MenuBarInk.contrast(ink, on: bar) >= MenuBarInk.minimumContrast, "\(tint) on \(bar): \(ink)")
            }
        }
    }

    @Test func aTintThatAlreadyReadsIsKept() {
        // The recording red and the dimmed grey read on a dark bar as they are.
        #expect(MenuBarInk.tintHex("#FF453A", bar: .dark) == "#FF453A")
        #expect(MenuBarInk.tintHex("#8E8E93", bar: .dark) == "#8E8E93")
    }

    @Test func theDimmedGreyStaysGreyOnALightBar() {
        // Just under 3:1 on a light bar as it is, so a touch deeper, still a neutral grey.
        let ink = try! #require(MenuBarInk.tintHex("#8E8E93", bar: .light))
        let (r, g, b) = MenuBarInk.channels(ink)!
        #expect(r == g && b > r && b - r <= 5 && r >= 0x70)
    }

    @Test func aPaleTintDeepensOnALightBarAndKeepsItsHue() {
        // The urgent break orange is too pale for a light bar: it gets darker, still orange.
        let ink = try! #require(MenuBarInk.tintHex("#FF9F0A", bar: .light))
        #expect(ink != "#FF9F0A")
        let (r, g, b) = MenuBarInk.channels(ink)!
        #expect(r > g && g > b)
        #expect(abs(Double(g) / Double(r) - 0x9F / 255.0) < 0.02)
        // It goes no darker than it has to.
        #expect(MenuBarInk.contrast(ink, on: .light) < MenuBarInk.minimumContrast + 0.3)
    }

    @Test func theContrastRatioIsWCAGs() {
        #expect(abs(MenuBarInk.contrast("#000000", on: .light) - (MenuBarInk.luminance("#F2F2F2") + 0.05) / 0.05) < 1e-9)
        #expect(MenuBarInk.contrast("#FFFFFF", on: .light) < 1.2)
        #expect(MenuBarInk.contrast("#FFFFFF", on: .dark) > 10)
    }
}
