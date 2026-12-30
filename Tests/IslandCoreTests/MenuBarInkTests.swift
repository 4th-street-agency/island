import Foundation
import Testing
@testable import IslandCore

@Suite struct MenuBarInkTests {
    /// The colours activities and calendars send: breaks, capture, recording, agents, downloads, the welcome sun, the
    /// dimmed break clock, battery levels and calendar colours.
    static let colours = ["#FF9F0A", "#64D2FF", "#FF453A", "#FF5FA2", "#34C759", "#30D158", "#FFD60A", "#8E8E93",
                          "#7D7AFF", "#FF9500", "#FF3B30", "#FF375F", "#FF2D55", "#BF5AF2", "#AF52DE", "#A2845E",
                          "#5856D6", "#32ADE6", "#30B0C7", "#007AFF", "#636366"]

    @Test func noTintFollowsTheMenuBarLikeTheOtherItems() {
        // Nil means the menu bar's own label colour: dark on a light bar, light on a dark one (Isaac 2026-12-30:
        // the white "6m" all but vanished on a light bar).
        #expect(MenuBarInk.tintHex(nil) == nil)
        #expect(MenuBarInk.tintHex("not a colour") == nil)
    }

    @Test func whiteIsTheLabelColour() {
        // Copied, Power and accessory peeks send white, meaning "plain": the label colour like the system items, so it
        // reads on a light bar too (audit 2026-12-30).
        for white in ["#FFFFFF", "#F5F5F5", "#FAF5E8", "#E5E5EA", "ffffff"] {
            #expect(MenuBarInk.tintHex(white) == nil, "\(white)")
        }
    }

    @Test func everyColourKeepsItsOriginalBrightShade() {
        // Isaac 2026-12-30, after seeing the darkened orange and sun: "use original bright colours". No darkening on
        // any bar.
        for colour in Self.colours {
            #expect(MenuBarInk.tintHex(colour) == colour, "\(colour)")
        }
        #expect(MenuBarInk.tintHex("ff9f0a") == "#FF9F0A")
    }

    @Test func aPaleButColouredTintIsStillAColour() {
        // Only near-neutral whites go to the label colour, never a light tint with a clear hue.
        #expect(MenuBarInk.tintHex("#FFD60A") == "#FFD60A")
        #expect(MenuBarInk.tintHex("#64D2FF") == "#64D2FF")
        #expect(MenuBarInk.tintHex("#FFB3D1") == "#FFB3D1")
    }
}
