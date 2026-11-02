import Foundation
import Testing
@testable import IslandCore

@Suite struct TrayStoreTests {
    func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tray-\(UUID())", isDirectory: true)
    }

    func makeSource(_ text: String = "hello") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID())/notes.txt")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Copy folders a crash or a quit left behind (an Undo window that never closed): only folders named like an item
    /// id that no item in the index uses, and not written to in the last hour.
    @Test func leftoverCopyFoldersAreTheUnusedItemFolders() {
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        let old = now.addingTimeInterval(-7_200)
        let kept = UUID(), orphan = UUID(), fresh = UUID(), moved = UUID()
        let items = [TrayItem(id: kept, kind: .file, name: "a.txt", storedPath: "\(kept.uuidString)/a.txt", addedAt: old),
                     // An item whose copy sits in another id's folder still keeps that folder.
                     TrayItem(id: UUID(), kind: .image, name: "b.png", storedPath: "\(moved.uuidString)/b.png", addedAt: old),
                     TrayItem(kind: .link, name: "c", link: "https://c.com", addedAt: old)]
        let folders = [TrayStore.Folder(name: kept.uuidString, modified: old),
                       TrayStore.Folder(name: moved.uuidString, modified: old),
                       TrayStore.Folder(name: orphan.uuidString, modified: old),
                       // Just written: an add still on its way into the index.
                       TrayStore.Folder(name: fresh.uuidString, modified: now.addingTimeInterval(-60)),
                       // Not named like an item id, or not quite: never touched.
                       TrayStore.Folder(name: "Notes", modified: old),
                       TrayStore.Folder(name: orphan.uuidString.lowercased(), modified: old),
                       TrayStore.Folder(name: "\(orphan.uuidString) copy", modified: old)]
        #expect(TrayStore.leftoverFolders(folders, items: items, now: now) == [orphan.uuidString])
        // An index that could not be read says nothing about which folders are used: nothing goes.
        #expect(TrayStore.leftoverFolders(folders, items: nil, now: now).isEmpty)
    }

    @Test func theLaunchSweepDeletesOnlyLeftoverFoldersInsideTheTray() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        let keptID = UUID(), orphanID = UUID()
        let path = try TrayStore.writeIntoTray(Data("kept".utf8), name: "kept.txt", root: root, id: keptID)
        store.insert(TrayItem(id: keptID, kind: .file, name: "kept.txt", storedPath: path, addedAt: Date()))
        _ = try TrayStore.writeIntoTray(Data("left".utf8), name: "left.txt", root: root, id: orphanID)
        // A loose file named like an id is not a copy folder.
        try Data("loose".utf8).write(to: root.appendingPathComponent(UUID().uuidString))
        let later = Date().addingTimeInterval(7_200)
        let reopened = TrayStore(root: root)
        let leftovers = reopened.leftoverFolders(now: later)
        #expect(leftovers.map(\.lastPathComponent) == [orphanID.uuidString])
        #expect(leftovers.allSatisfy { $0.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL })
        // No index yet (a tray never used): nothing is a leftover.
        let empty = makeRoot()
        defer { try? FileManager.default.removeItem(at: empty) }
        _ = try TrayStore.writeIntoTray(Data("x".utf8), name: "x.txt", root: empty, id: UUID())
        #expect(TrayStore(root: empty).leftoverFolders(now: later).isEmpty)
    }

    @Test func insertKeepsNewestFirstAndPersists() {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        store.insert(TrayItem(kind: .link, name: "a", link: "https://a.com", addedAt: Date(timeIntervalSince1970: 1)))
        store.insert(TrayItem(kind: .text, name: "b", text: "hello", addedAt: Date(timeIntervalSince1970: 2)))
        #expect(store.items.map(\.name) == ["b", "a"])
        #expect(TrayStore(root: root).items.map(\.name) == ["b", "a"])
    }

    @Test func copiesFilesInAndDeletesTheCopyOnRemove() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeSource()
        let store = TrayStore(root: root)
        let id = UUID()
        let path = try TrayStore.copyIntoTray(source, root: root, id: id)
        store.insert(TrayItem(id: id, kind: .file, name: "notes.txt", storedPath: path, addedAt: Date()))
        let copy = try #require(store.fileURL(for: store.items[0]))
        #expect(try String(contentsOf: copy, encoding: .utf8) == "hello")
        store.remove(id)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func referencesAreNeverDeleted() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeSource()
        let store = TrayStore(root: root)
        let item = TrayItem(kind: .image, name: "shot.png", referencePath: source.path, addedAt: Date())
        store.insert(item)
        #expect(store.item(referencing: source.path)?.id == item.id)
        store.remove(item.id)
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func trimmingDropsTheOldestAndItsCopy() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TrayStore(root: root)
        var firstCopy: URL?
        for index in 0...TrayStore.maxItems {
            let id = UUID()
            let path = try TrayStore.writeIntoTray(Data([UInt8(index % 255)]), name: "\(index).bin", root: root, id: id)
            store.insert(TrayItem(id: id, kind: .file, name: "\(index).bin", storedPath: path, addedAt: Date()))
            if index == 0 { firstCopy = store.fileURL(for: store.items[0]) }
        }
        #expect(store.items.count == TrayStore.maxItems)
        #expect(store.items.last?.name == "1.bin")
        #expect(!FileManager.default.fileExists(atPath: try #require(firstCopy).path))
    }

    @Test func writesDataIntoTheTray() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let path = try TrayStore.writeIntoTray(Data([1, 2, 3]), name: "image.png", root: root, id: id)
        #expect(path == "\(id.uuidString)/image.png")
        #expect(try Data(contentsOf: root.appendingPathComponent(path)) == Data([1, 2, 3]))
    }
}
