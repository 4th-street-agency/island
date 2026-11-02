import Foundation
import Testing
@testable import IslandCore

@Suite struct ClipboardLimitsTests {
    func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID())", isDirectory: true)
    }

    let t0 = Date(timeIntervalSince1970: 1_792_000_000)

    @Test func theStoreDropsTheOldestUnpinnedImagesWhenItIsFull() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        store.maxBytes = 3_900
        let oldest = ClipEntry(kind: .image, copiedAt: t0)
        let pinned = ClipEntry(kind: .image, copiedAt: t0 + 1)
        try store.add(oldest, imageData: Data(count: 1_000))
        try store.add(pinned, imageData: Data(count: 1_000))
        try store.togglePin(pinned.id)
        try store.add(ClipEntry.textEntry("text stays", sourceApp: nil, at: t0 + 2))
        let middle = ClipEntry(kind: .image, copiedAt: t0 + 3)
        try store.add(middle, imageData: Data(count: 1_000))
        #expect(store.entries.count == 4)
        let newest = ClipEntry(kind: .image, copiedAt: t0 + 4)
        try store.add(newest, imageData: Data(count: 1_000))
        #expect(!store.entries.contains { $0.id == oldest.id })
        #expect(store.imageData(for: oldest) == nil)
        #expect(store.entries.contains { $0.id == pinned.id })
        #expect(store.entries.contains { $0.id == middle.id })
        #expect(store.entries.contains { $0.text == "text stays" })
        #expect(store.byteCount() <= store.maxBytes)
    }

    @Test func pruningAlsoBringsAnOversizedStoreUnderItsCap() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ClipboardStore(root: root)
        for index in 0..<5 { try store.add(ClipEntry(kind: .image, copiedAt: t0 + Double(index)), imageData: Data(count: 1_000)) }
        let newest = try #require(store.entries.first)
        store.maxBytes = 2_500
        try store.prune(retentionDays: 30, now: t0)
        #expect(store.byteCount() <= 2_500)
        #expect(!store.entries.isEmpty && store.entries.count < 5)
        #expect(store.entries.first?.id == newest.id)
        #expect(try ClipboardStore(root: root).entries.count == store.entries.count)
    }

    @Test func bigImagesAreScaledToTheLongestSide() {
        #expect(ClipboardImages.scaledSize(width: 2000, height: 1000) == nil)
        #expect(ClipboardImages.scaledSize(width: 2560, height: 1600) == nil)
        let wide = ClipboardImages.scaledSize(width: 5120, height: 2880)
        #expect(wide?.width == 2560 && wide?.height == 1440)
        let tall = ClipboardImages.scaledSize(width: 3000, height: 6000)
        #expect(tall?.width == 1280 && tall?.height == 2560)
        #expect(ClipboardImages.needsScaling(byteCount: ClipboardImages.maxBytes + 1))
        #expect(!ClipboardImages.needsScaling(byteCount: ClipboardImages.maxBytes))
    }

    @Test func theImageCacheKeepsTheMostRecentlyUsed() {
        var cache = RecentCache<Int, String>(limit: 2)
        cache[1] = "a"
        cache[2] = "b"
        #expect(cache[1] == "a") // 1 is now the most recent
        cache[3] = "c"
        #expect(cache[2] == nil)
        #expect(cache[1] == "a")
        #expect(cache[3] == "c")
        #expect(cache.count == 2)
        cache[1] = nil
        #expect(cache.count == 1)
        cache.removeAll()
        #expect(cache.count == 0)
    }
}

