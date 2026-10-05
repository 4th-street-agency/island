import Foundation
import Testing
@testable import IslandCore

/// Sharing Island with a tester (2026-10-01): a first-run tour of five pages, shown once, never to someone upgrading.
@Suite struct OnboardingPageTests {
    @Test func pagesRunInTheTourOrder() {
        #expect(OnboardingPage.allCases == [.welcome, .permissions, .features, .places, .done])
        #expect(OnboardingPage.welcome.next == .permissions)
        #expect(OnboardingPage.places.next == .done)
        #expect(OnboardingPage.done.next == nil)
        #expect(OnboardingPage.welcome.previous == nil)
        #expect(OnboardingPage.permissions.previous == .welcome)
    }

    @Test func backShowsEverywhereButTheFirstPage() {
        #expect(!OnboardingPage.welcome.showsBack)
        for page in OnboardingPage.allCases.dropFirst() { #expect(page.showsBack) }
    }

    @Test func thePrimaryButtonSaysWhatItDoes() {
        #expect(OnboardingPage.welcome.primaryTitle(granted: 0) == "Continue")
        // Nothing granted yet: moving on is skipping, and saying so makes it clearly allowed.
        #expect(OnboardingPage.permissions.primaryTitle(granted: 0) == "Skip for now")
        #expect(OnboardingPage.permissions.primaryTitle(granted: 1) == "Continue")
        #expect(OnboardingPage.features.primaryTitle(granted: 0) == "Continue")
        #expect(OnboardingPage.done.primaryTitle(granted: 4) == "Finish")
    }

    @Test func dotsCountEveryPage() {
        #expect(OnboardingPage.count == 5)
        #expect(OnboardingPage.features.index == 2)
    }
}

@Suite struct OnboardingLaunchTests {
    let island: Set<String> = ["island.display", "breaks.enabled", "breaks.state.focus", "media.enabled"]

    @Test func aFreshInstallShowsTheTourAndHoldsPermissions() {
        #expect(OnboardingLaunch.decide(completed: nil, storedKeys: [], islandKeys: island) == .firstRun)
        // Keys macOS or AppKit write for any app are not Island preferences.
        #expect(OnboardingLaunch.decide(completed: nil, storedKeys: ["NSWindow Frame Island Settings", "NSNavLastRootDirectory"],
                                        islandKeys: island) == .firstRun)
    }

    @Test func anUpgradeNeverSeesTheTour() {
        #expect(OnboardingLaunch.decide(completed: nil, storedKeys: ["breaks.state.focus"], islandKeys: island) == .markDone)
        #expect(OnboardingLaunch.decide(completed: nil, storedKeys: ["island.display", "x"], islandKeys: island) == .markDone)
    }

    @Test func aTourNotFinishedShowsAgainAndKeepsItsHolds() {
        // The tester closed the window last time: the tour comes back, and what was held stays held.
        #expect(OnboardingLaunch.decide(completed: false, storedKeys: ["onboarding.completed", "breaks.state.focus"],
                                        islandKeys: island) == .resume)
    }

    @Test func aFinishedTourStaysAway() {
        #expect(OnboardingLaunch.decide(completed: true, storedKeys: [], islandKeys: island) == .none)
        #expect(OnboardingLaunch.decide(completed: true, storedKeys: ["breaks.enabled"], islandKeys: island) == .none)
    }
}

/// Island never asks macOS for a permission on its own on a fresh install: each waits for its Grant button.
@Suite struct PermissionHoldTests {
    /// Capture (2026-10-05): Screen Recording is listed, and never asked for on its own at first launch.
    @Test func screenRecordingIsListedButNotHeld() {
        #expect(OnboardingPermission.allCases == [.calendar, .accessibility, .bluetooth, .files, .screenRecording])
        #expect(!PermissionHold.firstRun.contains(.screenRecording))
        #expect(PermissionHold.decode("screenRecording,files") == [.screenRecording, .files])
    }

    @Test func aFirstRunHoldsEveryPermissionAFeatureWouldAskForAtLaunch() {
        // Accessibility is never asked for at launch (only from its own toggle), so it is not held.
        #expect(PermissionHold.firstRun == [.calendar, .bluetooth, .files])
    }

    @Test func holdsRoundTripThroughThePreference() {
        #expect(PermissionHold.encode([.files, .calendar]) == "calendar,files")
        #expect(PermissionHold.decode("calendar,files") == [.calendar, .files])
        #expect(PermissionHold.decode("") == [])
        #expect(PermissionHold.decode("files,nonsense,,bluetooth") == [.files, .bluetooth])
    }

    @Test func grantingReleasesOnlyThatPermission() {
        #expect(PermissionHold.releasing(.calendar, from: "bluetooth,calendar,files") == "bluetooth,files")
        #expect(PermissionHold.releasing(.calendar, from: "") == "")
    }
}

/// A quarantined copy (run from Downloads or straight off the disk image) is translocated by macOS to a random
/// read-only path, so its permissions and hooks would not stick: the welcome page offers to move it.
@Suite struct InstallLocationTests {
    let home = "/Users/tester"

    @Test func applicationsFoldersAreHome() {
        #expect(InstallLocation.of(bundlePath: "/Applications/Island.app", home: home) == .applications)
        #expect(InstallLocation.of(bundlePath: "/Users/tester/Applications/Island.app", home: home) == .applications)
        #expect(!InstallLocation.applications.shouldMove)
    }

    @Test func quarantinedPlacesOfferTheMove() {
        let translocated = "/private/var/folders/x1/abc/T/AppTranslocation/6F1E-22/d/Island.app"
        #expect(InstallLocation.of(bundlePath: translocated, home: home) == .translocated)
        #expect(InstallLocation.of(bundlePath: "/Volumes/Island 0.3.0/Island.app", home: home) == .diskImage)
        #expect(InstallLocation.of(bundlePath: "/Users/tester/Downloads/Island.app", home: home) == .downloads)
        for place in [InstallLocation.translocated, .diskImage, .downloads] { #expect(place.shouldMove) }
    }

    @Test func aBuildFolderIsLeftAlone() {
        // A developer running build/Island.app from the repo is not a tester with a quarantined copy.
        #expect(InstallLocation.of(bundlePath: "/Users/tester/Projects/Island/build/Island.app", home: home) == .other)
        #expect(!InstallLocation.other.shouldMove)
        // Not fooled by a folder that only starts like Downloads or Applications.
        #expect(InstallLocation.of(bundlePath: "/Users/tester/DownloadsOld/Island.app", home: home) == .other)
        #expect(InstallLocation.of(bundlePath: "/ApplicationsOld/Island.app", home: home) == .other)
    }
}

@Suite struct OnboardingCopyTests {
    @Test func breaksSummaryReadsTheSchedule() {
        #expect(OnboardingCopy.breaks(interval: 1200, short: 45, longEnabled: true, longEvery: 4)
            == "Every 20 mins, look away for 45 secs. Every 4th break is a long one.")
        #expect(OnboardingCopy.breaks(interval: 1800, short: 60, longEnabled: false, longEvery: 4)
            == "Every 30 mins, look away for 1 min.")
        #expect(OnboardingCopy.breaks(interval: 1200, short: 45, longEnabled: true, longEvery: 2)
            == "Every 20 mins, look away for 45 secs. Every 2nd break is a long one.")
    }

    @Test func ordinalsReadNaturally() {
        #expect(OnboardingCopy.ordinal(1) == "1st")
        #expect(OnboardingCopy.ordinal(3) == "3rd")
        #expect(OnboardingCopy.ordinal(11) == "11th")
        #expect(OnboardingCopy.ordinal(22) == "22nd")
    }

    @Test func greetingUsesTheFirstName() {
        #expect(OnboardingCopy.firstName(fullName: "Sam Rivera", accountName: "sam") == "Sam")
        #expect(OnboardingCopy.firstName(fullName: "", accountName: "sam") == "sam")
        #expect(OnboardingCopy.firstName(fullName: "  ", accountName: "sam") == "sam")
    }
}
