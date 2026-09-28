import Foundation
import Testing
@testable import IslandCore

@Suite struct ClipboardTests {
    func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID())", isDirectory: true)
    }

    let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func historyIsEncryptedAtRestAndReloads() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        try store.add(ClipEntry.textEntry("super secret phrase", sourceApp: "com.apple.Notes", at: t0))
        let raw = try Data(contentsOf: root.appendingPathComponent("history.enc"))
        #expect(!String(decoding: raw, as: UTF8.self).contains("super secret"))
        #expect(try ClipboardStore(root: root).entries.first?.text == "super secret phrase")
    }

    @Test func keyFileIsPrivate() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try ClipboardStore(root: root)
        let attributes = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("clipboard.key").path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func duplicateCopiesMoveToTheTop() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        try store.add(ClipEntry.textEntry("a", sourceApp: nil, at: t0))
        try store.add(ClipEntry.textEntry("b", sourceApp: nil, at: t0 + 1))
        let added = try store.add(ClipEntry.textEntry("a", sourceApp: nil, at: t0 + 2))
        #expect(!added)
        #expect(store.entries.map(\.text) == ["a", "b"])
        #expect(store.entries[0].copiedAt == t0 + 2)
    }

    @Test func imagesRoundTripAndAreDeletedWithTheirEntry() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        let entry = ClipEntry(kind: .image, copiedAt: t0)
        try store.add(entry, imageData: Data([9, 8, 7]))
        #expect(store.imageData(for: entry) == Data([9, 8, 7]))
        try store.delete([entry.id])
        #expect(store.imageData(for: entry) == nil)
        #expect(store.entries.isEmpty)
    }

    @Test func pinnedEntriesSurvivePruneAndClear() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        let old = ClipEntry.textEntry("old pinned", sourceApp: nil, at: t0 - 40 * 86_400)
        try store.add(old)
        try store.togglePin(old.id)
        try store.add(ClipEntry.textEntry("old", sourceApp: nil, at: t0 - 40 * 86_400))
        try store.add(ClipEntry.textEntry("new", sourceApp: nil, at: t0))
        try store.prune(retentionDays: 30, now: t0)
        #expect(Set(store.entries.compactMap(\.text)) == ["old pinned", "new"])
        try store.clearUnpinned()
        #expect(store.entries.map(\.text) == ["old pinned"])
    }

    @Test func unpinnedHistoryIsCapped() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        for index in 0..<(ClipboardStore.maxUnpinned + 5) {
            try store.add(ClipEntry.textEntry("item \(index)", sourceApp: nil, at: t0 + Double(index)))
        }
        #expect(store.entries.count == ClipboardStore.maxUnpinned)
        #expect(store.entries.first?.text == "item \(ClipboardStore.maxUnpinned + 4)")
    }

    @Test func filterRules() {
        #expect(!ClipboardFilter.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceApp: nil, ignoredApps: []))
        #expect(!ClipboardFilter.shouldRecord(types: ["public.utf8-plain-text"], sourceApp: "com.1password.1password", ignoredApps: []))
        #expect(!ClipboardFilter.shouldRecord(types: ["public.utf8-plain-text"], sourceApp: "com.bank.app", ignoredApps: ["com.bank.app"]))
        #expect(!ClipboardFilter.shouldRecord(types: [], sourceApp: nil, ignoredApps: []))
        #expect(ClipboardFilter.shouldRecord(types: ["public.utf8-plain-text"], sourceApp: "com.apple.Notes", ignoredApps: []))
    }

    @Test func textOverOneMegabyteIsNotKept() {
        #expect(ClipboardFilter.keepsText("a normal copy"))
        #expect(ClipboardFilter.keepsText(String(repeating: "x", count: ClipboardFilter.maxTextBytes)))
        #expect(!ClipboardFilter.keepsText(String(repeating: "x", count: ClipboardFilter.maxTextBytes + 1)))
        #expect(ClipboardFilter.maxTextBytes == 1_000_000)
    }

    @Test func linkDetectionAndPreviews() {
        #expect(ClipEntry.isLink("https://tryalcove.com"))
        #expect(!ClipEntry.isLink("see https://tryalcove.com"))
        #expect(!ClipEntry.isLink("ftp://example.com"))
        #expect(ClipEntry.textEntry("https://tryalcove.com", sourceApp: nil, at: t0).kind == .link)
        #expect(ClipEntry.textEntry("first line\nsecond", sourceApp: nil, at: t0).preview == "first line")
        #expect(ClipEntry(kind: .files, files: ["/a/one.pdf", "/b/two.png"], copiedAt: t0).preview == "one.pdf, two.png")
    }
}
