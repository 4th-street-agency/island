import Foundation
import Testing
@testable import IslandCore

@Suite struct ClipboardDeadFilesTests {
    func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID())", isDirectory: true)
    }

    let t0 = Date(timeIntervalSince1970: 1_792_000_000)
    let tray = URL(fileURLWithPath: "/Users/isaac/Library/Application Support/Island/Tray", isDirectory: true)

    @Test func aRowIsGoneWhenNoneOfItsFilesExist() {
        let entry = ClipEntry(kind: .files, files: ["/a/one.png", "/a/two.png"], copiedAt: t0)
        #expect(entry.filesAreGone { _ in false })
        #expect(!entry.filesAreGone { $0 == "/a/two.png" })
        #expect(entry.existingFiles { $0 == "/a/two.png" } == ["/a/two.png"])
        #expect(!ClipEntry.textEntry("hi", sourceApp: nil, at: t0).filesAreGone { _ in false })
    }

    @Test func rowsPointingIntoDeletedTrayCopiesAreDropped() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        let gone = tray.appendingPathComponent("AAA", isDirectory: true)
        let kept = tray.appendingPathComponent("BBB", isDirectory: true)
        let dead = ClipEntry(kind: .files, files: [gone.appendingPathComponent("shot.png").path], copiedAt: t0)
        let mixed = ClipEntry(kind: .files, files: [gone.appendingPathComponent("shot.png").path,
                                                    kept.appendingPathComponent("b.png").path], copiedAt: t0 + 1)
        let outside = ClipEntry(kind: .files, files: ["/Users/isaac/Desktop/gone.png"], copiedAt: t0 + 2)
        let pinned = ClipEntry(kind: .files, files: [gone.appendingPathComponent("x.png").path], copiedAt: t0 + 3)
        for entry in [dead, mixed, outside, pinned] { try store.add(entry) }
        try store.togglePin(pinned.id)
        let exists: (String) -> Bool = { $0.hasPrefix(kept.path) }
        let changed = try store.dropEntries(pointingInto: [gone], trayRoot: tray, exists: exists)
        #expect(changed)
        // The dead row goes; a row with a living tray file, a row outside the tray and a pinned row stay.
        #expect(Set(store.entries.map(\.id)) == [mixed.id, outside.id, pinned.id])
        #expect(try !store.dropEntries(pointingInto: [gone], trayRoot: tray, exists: exists))
    }
}
