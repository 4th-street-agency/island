import Foundation

/// The apps a call rings in, by bundle ID, and the name the island gives an app on a call (stress test
/// 2026-10-30). Browsers are left out: a Google Meet tab cannot be told apart from any other tab.
public enum CallApps {
    /// Bundle ID to name. Helpers count too ("com.tinyspeck.slackmacgap.helper" is Slack).
    public static let known: [String: String] = [
        "com.apple.FaceTime": "FaceTime",
        "com.apple.mobilephone": "Phone",
        "us.zoom.xos": "Zoom",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.hnc.Discord": "Discord",
        "Cisco-Systems.Spark": "Webex",
        "com.webex.meetingmanager": "Webex",
    ]

    /// The call app this bundle ID belongs to (the app itself or one of its helpers), or nil.
    public static func knownName(bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        if let name = known[bundleID] { return name }
        return known.first { bundleID.hasPrefix($0.key + ".") }?.value
    }

    /// What the island calls the app holding the microphone: a known call app's name, otherwise the process's
    /// own name without its helper part ("Google Chrome Helper (Renderer)" is Google Chrome). nil when unknown.
    public static func displayName(bundleID: String?, localizedName: String?) -> String? {
        if let name = knownName(bundleID: bundleID) { return name }
        guard var name = localizedName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        if let helper = name.range(of: " Helper") { name = String(name[..<helper.lowerBound]) }
        return name.isEmpty ? nil : name
    }

    /// The call apps playing audio now, by name.
    public static func playing(_ processes: [AudioProcessInput]) -> Set<String> {
        Set(processes.filter(\.isRunningOutput).compactMap { knownName(bundleID: $0.bundleID) })
    }

    /// A call app that started playing since the break began (a ring), for the break screen's Answer call. One
    /// already playing when it began is an app holding an output open, not a ring.
    public static func newlyPlaying(atStart: Set<String>, now: Set<String>) -> String? {
        now.subtracting(atStart).sorted().first
    }
}
