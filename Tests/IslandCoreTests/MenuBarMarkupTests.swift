import Foundation
import Testing
@testable import IslandCore

/// A click on a screenshot's menu bar item opens that screenshot in the markup editor (Isaac 2026-11-24).
@Suite("Menu bar markup") struct MenuBarMarkupTests {
    private static let now = Date(timeIntervalSince1970: 0)
    private let capture = TrayItem(kind: .image, name: "Island Capture.png", addedAt: now)
    private let saved = TrayItem(kind: .image, name: "Screenshot.png", addedAt: now)
    private let movie = TrayItem(kind: .file, name: "Recording.mp4", addedAt: now)

    @Test func theCaptureCardOpensItsOwnCapture() {
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.cardID, card: capture, saved: saved) == capture)
    }

    @Test func aSavedScreenshotOpensTheSavedFile() {
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.savedID, card: capture, saved: saved) == saved)
    }

    @Test func aRecordingIsLeftToTheCard() {
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.cardID, card: movie, saved: nil) == nil)
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.savedID, card: nil, saved: movie) == nil)
    }

    @Test func nothingToOpen() {
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.cardID, card: nil, saved: saved) == nil)
        #expect(MenuBarMarkup.target(activity: MenuBarMarkup.savedID, card: capture, saved: nil) == nil)
        #expect(MenuBarMarkup.target(activity: "timer", card: capture, saved: saved) == nil)
    }
}
