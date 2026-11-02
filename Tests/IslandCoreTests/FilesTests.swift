import Foundation
import Testing
@testable import IslandCore

@Suite struct FilesTests {
    let home = URL(fileURLWithPath: "/Users/isaac", isDirectory: true)

    @Test func screenshotFolder() {
        #expect(ScreenshotFiles.directory(fromDefaultsValue: nil, home: home).path == "/Users/isaac/Desktop")
        #expect(ScreenshotFiles.directory(fromDefaultsValue: "~/Pictures/Shots", home: home).path == "/Users/isaac/Pictures/Shots")
        #expect(ScreenshotFiles.directory(fromDefaultsValue: "/Volumes/Work/Shots", home: home).path == "/Volumes/Work/Shots")
    }

    @Test func screenshotNames() {
        #expect(ScreenshotFiles.isScreenshot(filename: "Screenshot 2026-09-28 at 10.42.13.png"))
        #expect(ScreenshotFiles.isScreenshot(filename: "Screen Recording 2026-09-28 at 10.42.13.mov"))
        #expect(!ScreenshotFiles.isScreenshot(filename: ".Screenshot 2026-09-28 at 10.42.13.png"))
        #expect(!ScreenshotFiles.isScreenshot(filename: "notes.png"))
        #expect(!ScreenshotFiles.isScreenshot(filename: "Screenshot list.txt"))
    }

    @Test func screenshotKindFollowsTheFileType() {
        #expect(ScreenshotFiles.kind(of: "Screenshot 2026-09-28 at 10.42.13.png") == .image)
        #expect(ScreenshotFiles.kind(of: "Screenshot 2026-09-28 at 10.42.13.HEIC") == .image)
        #expect(ScreenshotFiles.kind(of: "Screen Recording 2026-09-28 at 10.42.13.mov") == .file)
    }

    @Test func moviesAreNeitherEditableNorImages() {
        let movie = TrayItem(kind: .image, name: "Screen Recording 2026-09-28 at 10.42.13.mov", addedAt: Date())
        let shot = TrayItem(kind: .image, name: "Screenshot 2026-09-28 at 10.42.13.png", addedAt: Date())
        let file = TrayItem(kind: .file, name: "notes.png", addedAt: Date())
        #expect(movie.isMovie)
        #expect(!movie.isImageFile)
        #expect(shot.isImageFile)
        #expect(!file.isImageFile)
    }

    @Test func finishedDownloadNames() {
        #expect(DownloadClassifier.finalName(of: "Figma.dmg.download") == "Figma.dmg")
        #expect(DownloadClassifier.finalName(of: "report.pdf.crdownload") == "report.pdf")
        #expect(DownloadClassifier.finalName(of: "video.mp4.part") == "video.mp4")
        // Chrome's temporary name says nothing about the final one.
        #expect(DownloadClassifier.finalName(of: "Unconfirmed 123456.crdownload") == nil)
        #expect(DownloadClassifier.finalName(of: "notes.txt") == nil)
    }

    @Test func onlyACompletedFileCountsAsDownloaded() {
        #expect(DownloadClassifier.isCompleted(name: "report.pdf", size: 2048))
        #expect(!DownloadClassifier.isCompleted(name: "report.pdf", size: 0))
        #expect(!DownloadClassifier.isCompleted(name: "report.pdf", size: nil))
        #expect(!DownloadClassifier.isCompleted(name: "report.pdf.crdownload", size: 2048))
        #expect(!DownloadClassifier.isCompleted(name: "Figma.dmg.download", size: 2048))
        #expect(!DownloadClassifier.isCompleted(name: "video.mp4.part", size: 2048))
    }

    @Test func downloadKindsAndNames() {
        #expect(DownloadClassifier.kind(of: "Figma.dmg.download") == .safari)
        #expect(DownloadClassifier.kind(of: "report.pdf.crdownload") == .chromium)
        #expect(DownloadClassifier.kind(of: "video.mp4.part") == .firefox)
        #expect(DownloadClassifier.kind(of: "report.pdf") == nil)
        #expect(DownloadClassifier.kind(of: ".hidden.crdownload") == nil)
        #expect(DownloadClassifier.displayName(of: "report.pdf.crdownload") == "report.pdf")
        #expect(DownloadClassifier.displayName(of: "Unconfirmed 123456.crdownload") == "Download")
    }

    @Test func safariInfoPlist() throws {
        let plist: [String: Any] = ["DownloadEntryProgressBytesSoFar": 2_500_000, "DownloadEntryProgressTotalToLoad": 10_000_000]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let progress = try #require(SafariDownloadInfo.progress(fromInfoPlist: data))
        #expect(progress.received == 2_500_000)
        #expect(progress.total == 10_000_000)
    }

    @Test func trackerSmoothsSpeed() {
        var tracker = DownloadProgressTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        _ = tracker.update(id: "a", name: "a", received: 0, total: 10_000, at: t0)
        let first = tracker.update(id: "a", name: "a", received: 1_000, total: 10_000, at: t0 + 1)
        #expect(first.bytesPerSecond == 1_000)
        let second = tracker.update(id: "a", name: "a", received: 3_000, total: 10_000, at: t0 + 2)
        #expect(second.bytesPerSecond == 1_300)
        #expect(second.fraction == 0.3)
        let unknown = tracker.update(id: "b", name: "b", received: 5, total: nil, at: t0)
        #expect(unknown.fraction == nil)
    }

    @Test func byteRateReadsAsPerSecond() {
        #expect(ByteText.rate(2_400_000).hasSuffix("/s"))
    }
}
