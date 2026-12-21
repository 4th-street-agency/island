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
        // Invisible marks count as nothing (MediaRemoteUIService's name is only a left-to-right mark).
        let invisible = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard var name = localizedName.map({ String(String.UnicodeScalarView($0.unicodeScalars.filter { !invisible.contains($0) || $0 == " " })) })?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        if let helper = name.range(of: " Helper") { name = String(name[..<helper.lowerBound]) }
        return name.isEmpty ? nil : name
    }

    /// What the pause log calls a recorder: its `displayName`, else its bundle ID, else its program, else its number.
    public static func recorderLabel(pid: Int32, name: String?, process: AudioProcessInput?) -> String {
        name ?? process?.bundleID ?? process?.path.map { ($0 as NSString).lastPathComponent } ?? "Process \(pid)"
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

/// Apps that use the microphone without being on a call, such as dictation and voice assistants: they never pause
/// breaks (Isaac 2026-12-03: Grok Bot held the microphone for 13 minutes twice, and Murmur dictated for 36 s).
public enum NotCallApps {
    /// The stored list until it is changed in Settings: Murmur, Grok Bot, and Claude's dictation in its desktop app
    /// and in Claude Code (Isaac 2026-12-17).
    public static let defaults = "com.isaacwinters.murmur,com.anysphere.sand,com.anthropic.claudefordesktop,com.anthropic.claude-code"

    /// The stored list: bundle IDs separated by commas.
    public static func parse(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// macOS services that record without being a call, left out whatever the Settings list says. The Now Playing
    /// service reads audio to draw its music waveform, with no mic indicator (call-pause.log, 2026-12-10), and
    /// CoreSpeech listens for "Hey Siri" (2026-12-12).
    public static let system: Set<String> = ["com.apple.MediaRemoteUIService", "com.apple.CoreSpeech"]

    /// The same for daemons with no bundle ID, by exact path: historicalaudiod records for "Hey Siri", with no mic
    /// indicator (2026-12-17). An app on a call records in its own process too, so calls still count.
    public static let systemPaths: Set<String> = ["/usr/libexec/historicalaudiod"]

    /// Whether this process is left out, by its bundle ID or its path.
    public static func contains(_ process: AudioProcessInput, in ids: Set<String>) -> Bool {
        contains(process.bundleID, in: ids) || process.path.map(systemPaths.contains) ?? false
    }

    /// Whether this bundle ID is a `system` service, one of `ids` or a helper of one ("com.anysphere.sand.helper").
    public static func contains(_ bundleID: String?, in ids: Set<String>) -> Bool {
        guard let bundleID else { return false }
        let all = ids.union(system)
        return all.contains(bundleID) || all.contains { bundleID.hasPrefix($0 + ".") }
    }
}
