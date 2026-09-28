import Foundation
import IslandCore

/// `Island --hook-cursor`: Cursor pipes one hook event on stdin. Island observes only: it always prints
/// `{}` and exits 0, so Cursor's own approval behavior is never changed by Island being installed.
enum CursorHookEntry {
    static func run() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        if let line = CursorHookCompactor.line(fromHookInput: input, now: Date()) {
            HookEntry.append(line)
        }
        print("{}")
    }
}
