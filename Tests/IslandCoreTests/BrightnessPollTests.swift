import Testing
@testable import IslandCore

@Suite struct BrightnessPollTests {
    @Test func tinyDriftWithoutAKeyPressStaysQuiet() {
        #expect(!BrightnessPoll.shouldShow(from: 0.62, to: 0.63, secondsSinceKeyPress: nil))
        #expect(!BrightnessPoll.shouldShow(from: 0.62, to: 0.63, secondsSinceKeyPress: 30))
    }

    @Test func aChangeSoonAfterAKeyPressShows() {
        #expect(BrightnessPoll.shouldShow(from: 0.62, to: 0.63, secondsSinceKeyPress: 0.3))
        #expect(BrightnessPoll.shouldShow(from: 0.62, to: 0.63, secondsSinceKeyPress: 1))
    }

    @Test func aKeyPressOverASecondAgoDoesNotCount() {
        #expect(!BrightnessPoll.shouldShow(from: 0.62, to: 0.63, secondsSinceKeyPress: 1.01))
    }

    @Test func aBigJumpShowsWithoutAKeyPress() {
        #expect(BrightnessPoll.shouldShow(from: 0.5, to: 0.56, secondsSinceKeyPress: nil))
        #expect(BrightnessPoll.shouldShow(from: 0.5, to: 0.44, secondsSinceKeyPress: nil))
        #expect(!BrightnessPoll.shouldShow(from: 0.5, to: 0.54, secondsSinceKeyPress: nil))
    }

    @Test func noChangeNeverShowsEvenRightAfterAKey() {
        #expect(!BrightnessPoll.shouldShow(from: 0.5, to: 0.5, secondsSinceKeyPress: 0.1))
        #expect(!BrightnessPoll.shouldShow(from: 0.5, to: 0.502, secondsSinceKeyPress: 0.1))
    }
}
