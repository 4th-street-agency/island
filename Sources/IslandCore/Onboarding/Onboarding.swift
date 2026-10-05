import Foundation

/// The first-run tour's pages, in order: a welcome, permissions one by one, features to turn on, where things live,
/// and done.
public enum OnboardingPage: Int, CaseIterable, Sendable {
    case welcome, permissions, features, places, done

    public static var count: Int { allCases.count }
    public var index: Int { rawValue }
    public var next: OnboardingPage? { OnboardingPage(rawValue: rawValue + 1) }
    public var previous: OnboardingPage? { OnboardingPage(rawValue: rawValue - 1) }
    public var showsBack: Bool { previous != nil }

    /// The bottom right button. On the permissions page, with nothing granted yet, moving on is skipping.
    public func primaryTitle(granted: Int) -> String {
        switch self {
        case .done: return "Finish"
        case .permissions where granted == 0: return "Skip for now"
        default: return "Continue"
        }
    }
}

/// Whether this launch shows the tour.
public enum OnboardingLaunch {
    public enum Decision: Equatable, Sendable {
        /// Never run before: show the tour and hold the permissions a feature would ask for at launch.
        case firstRun
        /// Started but not finished (the window was closed): show it again, keeping what is still held.
        case resume
        /// An upgrade from a version without the tour: mark it done so it never shows.
        case markDone
        case none
    }

    /// `completed` is the stored `onboarding.completed` (nil when never written), `storedKeys` every key in Island's
    /// defaults domain, `islandKeys` every preference key Island itself writes.
    public static func decide(completed: Bool?, storedKeys: Set<String>, islandKeys: Set<String>) -> Decision {
        switch completed {
        case true?: return .none
        case false?: return .resume
        case nil: return storedKeys.isDisjoint(with: islandKeys) ? .firstRun : .markDone
        }
    }
}

/// The permissions the tour's second page lists, also the ids stored in the held list.
public enum OnboardingPermission: String, CaseIterable, Sendable {
    case calendar, accessibility, bluetooth, files, screenRecording
}

/// Permissions a feature must not ask macOS for on its own: on a fresh install every one a feature would ask for at
/// launch, each released by its Grant button. Stored as a comma separated list.
public enum PermissionHold {
    public static let firstRun: Set<OnboardingPermission> = [.calendar, .bluetooth, .files]

    public static func decode(_ raw: String) -> Set<OnboardingPermission> {
        Set(raw.split(separator: ",").compactMap { OnboardingPermission(rawValue: String($0)) })
    }

    public static func encode(_ held: Set<OnboardingPermission>) -> String {
        held.map(\.rawValue).sorted().joined(separator: ",")
    }

    public static func releasing(_ permission: OnboardingPermission, from raw: String) -> String {
        var held = decode(raw)
        held.remove(permission)
        return encode(held)
    }
}

/// Where the running copy of Island is. A quarantined copy opened from Downloads or the disk image runs from a
/// random read-only path (App Translocation), so its hooks and login item would point nowhere next time.
public enum InstallLocation: Equatable, Sendable {
    case applications, translocated, diskImage, downloads, other

    public static func of(bundlePath: String, home: String) -> InstallLocation {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        if bundlePath.hasPrefix("/Applications/") || bundlePath.hasPrefix(home + "/Applications/") { return .applications }
        if bundlePath.contains("/AppTranslocation/") { return .translocated }
        if bundlePath.hasPrefix("/Volumes/") { return .diskImage }
        if bundlePath.hasPrefix(home + "/Downloads/") { return .downloads }
        return .other
    }

    public var shouldMove: Bool {
        switch self {
        case .translocated, .diskImage, .downloads: return true
        case .applications, .other: return false
        }
    }
}

/// Words on the tour built from settings.
public enum OnboardingCopy {
    public static func breaks(interval: TimeInterval, short: TimeInterval, longEnabled: Bool, longEvery: Int) -> String {
        let base = "Every \(BreakText.duration(interval)), look away for \(BreakText.duration(short))."
        return longEnabled ? base + " Every \(ordinal(longEvery)) break is a long one." : base
    }

    public static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
        return "\(n)\(suffix)"
    }

    /// The Mac account's first name, or its short name when the account has no full name.
    public static func firstName(fullName: String, accountName: String) -> String {
        fullName.split(separator: " ").first.map(String.init) ?? accountName
    }
}
