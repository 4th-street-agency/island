import Foundation

/// Only one Island may run: two copies each keep their own break schedule, media key tap and HUD (2026-10-02, a
/// login item pointed at the build folder). The copy in /Applications always wins; otherwise the one already
/// running stays.
public enum InstancePolicy {
    public struct Instance: Equatable, Sendable {
        public var pid: Int32
        public var path: String
        public init(pid: Int32, path: String) {
            self.pid = pid
            self.path = path
        }
    }

    public enum Decision: Equatable, Sendable {
        case carryOn
        case endOthers([Int32])
        case quitSelf
    }

    public static func decide(selfPath: String, others: [Instance]) -> Decision {
        guard !others.isEmpty else { return .carryOn }
        return isInstalled(selfPath) ? .endOthers(others.map(\.pid)) : .quitSelf
    }

    /// Launch at login is registered for the running bundle, so only the installed copy may register it; a build
    /// folder or a mounted disk image would leave a login item pointing somewhere temporary.
    public static func mayRegisterLoginItem(path: String) -> Bool { isInstalled(path) }

    static func isInstalled(_ path: String) -> Bool { path.hasPrefix("/Applications/") }
}
