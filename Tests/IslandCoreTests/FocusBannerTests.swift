import Testing
@testable import IslandCore

@Suite struct FocusBannerTests {
    private func read(_ texts: [String], symbols: [String] = []) -> FocusChange? {
        FocusBanner.read(texts: texts, symbols: symbols, onWord: "On", offWord: "Off")
    }

    @Test func readsTheNameAndStateFromSeparateLabels() {
        #expect(read(["Do Not Disturb", "On"], symbols: ["moon.fill"])
            == FocusChange(name: "Do Not Disturb", isOn: true, symbol: "moon.fill"))
        #expect(read(["Sleep", "Off"], symbols: ["bed.double.fill"])
            == FocusChange(name: "Sleep", isOn: false, symbol: "bed.double.fill"))
    }

    @Test func readsThemFromOneLabel() {
        #expect(read(["Do Not Disturb, On"]) == FocusChange(name: "Do Not Disturb", isOn: true, symbol: nil))
        #expect(read(["Work\nOff"]) == FocusChange(name: "Work", isOn: false, symbol: nil))
    }

    @Test func aRepeatedLabelCountsOnce() {
        #expect(read(["Reading", "Reading", "On"])?.name == "Reading")
    }

    /// The first image is the Focus's own symbol; without one the display falls back to the moon.
    @Test func keepsTheFirstSymbol() {
        #expect(read(["Work", "On"], symbols: ["briefcase.fill", "xmark"])?.symbol == "briefcase.fill")
    }

    @Test func stateMatchesInAnyCase() {
        #expect(read(["Personal", "ON"])?.isOn == true)
    }

    @Test func aFocusNamedForTheStateStillNeedsAState() {
        #expect(read(["Off"]) == nil)
        #expect(read(["On", "Off"]) == nil)
    }

    /// The banner is still filling in: nothing to show yet.
    @Test func incompleteBannersReadAsNothing() {
        #expect(read([]) == nil)
        #expect(read(["Do Not Disturb"]) == nil)
        #expect(read(["   ", ""]) == nil)
    }

    @Test func worksInTheSystemLanguage() {
        #expect(FocusBanner.read(texts: ["Ne pas déranger", "Activé"], symbols: [], onWord: "Activé", offWord: "Désactivé")
            == FocusChange(name: "Ne pas déranger", isOn: true, symbol: nil))
    }
}
