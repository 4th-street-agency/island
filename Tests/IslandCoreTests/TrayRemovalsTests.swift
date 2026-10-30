import Foundation
import Testing
@testable import IslandCore

@Suite struct TrayRemovalsTests {
    let t0 = Date(timeIntervalSince1970: 1_792_000_000)

    func item(_ name: String, age: TimeInterval = 0) -> TrayItem {
        TrayItem(kind: .text, name: name, text: name, addedAt: t0 - age)
    }

    @Test func removedItemsWaitFiveSecondsBeforeTheyAreDue() {
        var removals = TrayRemovals()
        #expect(removals.isEmpty)
        removals.add([item("a"), item("b")], at: t0)
        #expect(removals.count == 2)
        #expect(removals.takeDue(at: t0 + 4.9).isEmpty)
        #expect(removals.count == 2)
        #expect(removals.takeDue(at: t0 + TrayRemovals.delay).map(\.name) == ["a", "b"])
        #expect(removals.isEmpty)
        #expect(removals.deadline == nil)
    }

    @Test func anotherRemoveJoinsThePendingOneAndRestartsTheWait() {
        var removals = TrayRemovals()
        removals.add([item("a")], at: t0)
        removals.add([item("b")], at: t0 + 3)
        #expect(removals.deadline == t0 + 3 + TrayRemovals.delay)
        #expect(removals.takeDue(at: t0 + 6).isEmpty)
        #expect(removals.takeDue(at: t0 + 8).map(\.name) == ["a", "b"])
    }

    @Test func undoGivesEverythingBack() {
        var removals = TrayRemovals()
        removals.add([item("a")], at: t0)
        removals.add([item("b"), item("c")], at: t0 + 1)
        #expect(removals.undo().map(\.name) == ["a", "b", "c"])
        #expect(removals.isEmpty)
        #expect(removals.takeDue(at: t0 + 60).isEmpty)
    }

    @Test func quittingTakesEverythingAtOnce() {
        var removals = TrayRemovals()
        removals.add([item("a")], at: t0)
        #expect(removals.takeAll().map(\.name) == ["a"])
        #expect(removals.isEmpty)
    }

    @Test func addingNothingChangesNothing() {
        var removals = TrayRemovals()
        removals.add([], at: t0)
        #expect(removals.isEmpty)
        #expect(removals.deadline == nil)
    }

    @Test func theBannerCountsItems() {
        var removals = TrayRemovals()
        removals.add([item("a")], at: t0)
        #expect(removals.title == "Removed 1 item")
        removals.add((0..<5).map { item("\($0)") }, at: t0)
        #expect(removals.title == "Removed 6 items")
    }
}

@Suite struct TrayStoreBatchTests {
    func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tray-\(UUID())", isDirectory: true)
    }

    let t0 = Date(timeIntervalSince1970: 1_792_000_000)

    func stored(_ store: TrayStore, _ name: String, age: TimeInterval) throws -> TrayItem {
        let id = UUID()
        let path = try TrayStore.writeIntoTray(Data(name.utf8), name: name, root: store.root, id: id)
        let item = TrayItem(id: id, kind: .file, name: name, storedPath: path, addedAt: t0 - age)
        store.insert(item)
        return item
    }

    @Test func takingManyItemsSavesOnceAndKeepsTheirFiles() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        let c = try stored(store, "c.txt", age: 30)
        _ = try stored(store, "b.txt", age: 20)
        let a = try stored(store, "a.txt", age: 10)
        let saves = store.saveCount
        let taken = store.take([a.id, c.id])
        #expect(taken.map(\.name) == ["a.txt", "c.txt"])
        #expect(store.items.map(\.name) == ["b.txt"])
        #expect(store.saveCount == saves + 1)
        #expect(TrayStore(root: root).items.map(\.name) == ["b.txt"])
        #expect(FileManager.default.fileExists(atPath: try #require(store.fileURL(for: a)).path))
    }

    @Test func restorePutsItemsBackWhereTheyWere() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        let d = try stored(store, "d.txt", age: 40)
        let c = try stored(store, "c.txt", age: 30)
        _ = try stored(store, "b.txt", age: 20)
        let a = try stored(store, "a.txt", age: 10)
        let taken = store.take([a.id, c.id, d.id])
        let saves = store.saveCount
        store.restore(taken)
        #expect(store.items.map(\.name) == ["a.txt", "b.txt", "c.txt", "d.txt"])
        #expect(store.saveCount == saves + 1)
        #expect(TrayStore(root: root).items.map(\.name) == ["a.txt", "b.txt", "c.txt", "d.txt"])
    }

    @Test func deletingCopiesRemovesStoredFoldersButNeverReferences() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        let copy = try stored(store, "a.txt", age: 0)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("shot-\(UUID()).png")
        try Data([1]).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let reference = TrayItem(kind: .image, name: "shot.png", referencePath: outside.path, addedAt: t0)
        store.insert(reference)
        let folder = try #require(store.fileURL(for: copy)).deletingLastPathComponent()
        let deleted = store.deleteCopies(of: store.take([copy.id, reference.id]))
        #expect(deleted.map(\.path) == [folder.path])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @Test func trimmingReportsWhatItDeleted() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        for index in 0..<TrayStore.maxItems { _ = try stored(store, "\(index).txt", age: Double(1000 - index)) }
        let oldest = try #require(store.items.last)
        let id = UUID()
        let path = try TrayStore.writeIntoTray(Data([1]), name: "new.txt", root: root, id: id)
        let trimmed = store.insert(TrayItem(id: id, kind: .file, name: "new.txt", storedPath: path, addedAt: t0))
        #expect(trimmed.map(\.id) == [oldest.id])
    }
}
