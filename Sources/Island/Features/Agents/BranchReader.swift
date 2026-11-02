import Foundation
import IslandCore

/// Reads the branch a working directory is on straight from the repository files, with no subprocess.
/// A worktree has a `.git` file that points at its own gitdir; a plain checkout has a `.git` directory.
enum BranchReader {
    static func branch(inDirectory cwd: String) -> String? {
        let fm = FileManager.default
        var directory = URL(fileURLWithPath: cwd)
        for _ in 0..<8 {
            let marker = directory.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: marker.path, isDirectory: &isDirectory) {
                var repoDir = marker
                if !isDirectory.boolValue {
                    guard let pointer = try? String(contentsOf: marker, encoding: .utf8),
                          let line = pointer.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") }) else { return nil }
                    let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                    repoDir = URL(fileURLWithPath: path, relativeTo: directory)
                }
                guard let head = try? String(contentsOf: repoDir.appendingPathComponent("HEAD"), encoding: .utf8) else { return nil }
                return AgentTitle.branch(fromHead: head)
            }
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path { return nil }
            directory = parent
        }
        return nil
    }
}
