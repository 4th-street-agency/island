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
