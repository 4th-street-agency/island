import Testing
@testable import IslandCore

/// Two copies of Island ran at once (a login item pointed at the build folder): each had its own break schedule,
/// media key tap and HUD. One copy may run, and the one in /Applications wins.
@Suite struct InstancePolicyTests {
    @Test func aloneItCarriesOn() {
        #expect(InstancePolicy.decide(selfPath: "/Applications/Island.app", others: []) == .carryOn)
    }

    @Test func theApplicationsCopyEndsTheOthers() {
        let others = [InstancePolicy.Instance(pid: 848, path: "/Users/isaac/Projects/Island/build/Island.app")]
        #expect(InstancePolicy.decide(selfPath: "/Applications/Island.app", others: others) == .endOthers([848]))
    }

    @Test func aCopyElsewhereStepsAsideForTheApplicationsOne() {
        let others = [InstancePolicy.Instance(pid: 2510, path: "/Applications/Island.app")]
        #expect(InstancePolicy.decide(selfPath: "/Users/isaac/Projects/Island/build/Island.app", others: others) == .quitSelf)
    }

    @Test func twoCopiesElsewhereKeepTheOneAlreadyRunning() {
        let others = [InstancePolicy.Instance(pid: 900, path: "/tmp/a/Island.app")]
        #expect(InstancePolicy.decide(selfPath: "/tmp/b/Island.app", others: others) == .quitSelf)
    }

    @Test func onlyAppsInApplicationsMayRegisterForLogin() {
        #expect(InstancePolicy.mayRegisterLoginItem(path: "/Applications/Island.app"))
        #expect(!InstancePolicy.mayRegisterLoginItem(path: "/Users/isaac/Projects/Island/build/Island.app"))
        #expect(!InstancePolicy.mayRegisterLoginItem(path: "/Volumes/Island 0.5.2/Island.app"))
    }
}
