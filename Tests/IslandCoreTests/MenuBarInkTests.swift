import Foundation
import Testing
@testable import IslandCore

@Suite struct MenuBarInkTests {
    /// The colours activities and calendars send: breaks, capture, recording, agents, downloads, the welcome sun, the
    /// dimmed break clock, battery levels, the white of Copied, Power and accessories, and calendar colours.
    static let tints = ["#FF9F0A", "#64D2FF", "#FF453A", "#FF5FA2", "#34C759", "#30D158", "#FFD60A", "#8E8E93",
                        "#FFFFFF", "#7D7AFF", "#FF9500", "#FF3B30", "#FF375F", "#FF2D55", "#BF5AF2", "#AF52DE",
                        "#A2845E", "#5856D6", "#32ADE6", "#30B0C7", "#007AFF", "#636366"]

    /// A light menu bar over a light wallpaper as measured in Isaac's screenshot (2026-12-30).
    static let measuredLightBar = "#EDEAEA"

    static func ratio(_ a: String, _ b: String) -> Double {
        let la = MenuBarInk.luminance(a), lb = MenuBarInk.luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    @Test func noTintFollowsTheMenuBarLikeTheOtherItems() {
        // Nil means the menu bar's own label colour: dark on a light bar, light on a dark one (Isaac 2026-12-30:
        // the white "6m" all but vanished on a light bar).
        #expect(MenuBarInk.tintHex(nil, bar: .light) == nil)
        #expect(MenuBarInk.tintHex(nil, bar: .dark) == nil)
        #expect(MenuBarInk.tintHex("not a colour", bar: .light) == nil)
    }

    @Test func whiteIsTheLabelColourNotAGrey() {
        // Copied, Power and accessory peeks send white, meaning "plain": on a light bar that is the dark label colour
        // like the system items, not a faded grey (audit 2026-12-30).
        for white in ["#FFFFFF", "#F5F5F5", "#FAF5E8"] {
            #expect(MenuBarInk.tintHex(white, bar: .light) == nil, "\(white)")
            #expect(MenuBarInk.tintHex(white, bar: .dark) == nil, "\(white)")
        }
    }

    @Test func everyKeptTintReadsOnTheMeasuredLightBar() {
        // The reference must not be lighter than the real bar, or a "3:1" tint falls short on screen.
        #expect(MenuBarInk.luminance(MenuBarInk.backgroundHex(.light)) <= MenuBarInk.luminance(Self.measuredLightBar))
        for tint in Self.tints {
            guard let ink = MenuBarInk.tintHex(tint, bar: .light) else { continue }
            #expect(Self.ratio(ink, Self.measuredLightBar) >= MenuBarInk.minimumContrast, "\(tint): \(ink)")
        }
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
        #expect(MenuBarInk.tintHex("#007AFF", bar: .light) == "#007AFF")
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
        #expect(abs(MenuBarInk.contrast("#000000", on: .light) - (MenuBarInk.luminance(MenuBarInk.backgroundHex(.light)) + 0.05) / 0.05) < 1e-9)
        #expect(MenuBarInk.contrast("#FFFFFF", on: .light) < 1.4)
        #expect(MenuBarInk.contrast("#FFFFFF", on: .dark) > 10)
    }
}
