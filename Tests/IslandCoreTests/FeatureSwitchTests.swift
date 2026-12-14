import Foundation
import Testing
@testable import IslandCore

/// Settings > General > Features (Isaac 2026-10-06, option A): one switch per feature; off stops it and hides its
/// tab, header icon and Settings page.
@Suite struct FeatureSwitchTests {
    @Test func theSwitchesRunInTheSettingsOrder() {
        #expect(FeatureSwitch.allCases == [.nowPlaying, .calendar, .agents, .breaks, .timer, .tray, .clipboard,
                                           .capture, .hud, .trackpad, .power])
        #expect(FeatureSwitch.allCases.map(\.title) == [
            "Now Playing", "Calendar", "Agents", "Breaks", "Timer and keep awake", "Tray", "Clipboard", "Capture",
            "Volume and brightness", "Trackpad", "Power and AirPods",
        ])
        for feature in FeatureSwitch.allCases {
            #expect(!feature.title.contains("\u{2014}") && !feature.title.contains("\u{2013}"))
        }
    }

    @Test func eachSwitchHasItsOwnKeyOnTheGeneralPage() {
        let keys = FeatureSwitch.allCases.map(\.prefKey)
        #expect(Set(keys).count == keys.count)
        for key in keys {
            #expect(key.rawValue.hasPrefix("feature."))
            #expect(SettingsPage.placement(of: key) == .control(.general))
        }
        #expect(FeatureSwitch.breaks.prefKey == .featureBreaks)
    }

    @Test func eachSwitchOwnsItsTabsAndPage() {
        #expect(FeatureSwitch.nowPlaying.tabs == [.media])
        #expect(FeatureSwitch.timer.tabs == [.timer])
        #expect(FeatureSwitch.tray.tabs == [.tray])
        #expect(FeatureSwitch.clipboard.tabs == [.clipboard])
        #expect(FeatureSwitch.capture.tabs.isEmpty)
        #expect(FeatureSwitch.tray.page == .tray)
        #expect(FeatureSwitch.clipboard.page == .tray)
        #expect(FeatureSwitch.power.page == .power)
        #expect(FeatureSwitch.trackpad.tabs.isEmpty)
        #expect(FeatureSwitch.trackpad.page == .trackpad)
        #expect(FeatureSwitch.trackpad.prefKey == .featureTrackpad)
        // Every tab belongs to exactly one switch.
        for tab in PanelTab.allCases {
            #expect(FeatureSwitch.allCases.filter { $0.tabs.contains(tab) }.count == 1, "\(tab)")
        }
    }

    @Test func everythingOnHidesNothing() {
        let all = Set(FeatureSwitch.allCases)
        #expect(FeatureSwitch.hiddenTabs(enabled: all).isEmpty)
        #expect(FeatureSwitch.visiblePages(enabled: all) == SettingsPage.allCases)
    }

    @Test func aSwitchOffHidesItsTabsAndPage() {
        let enabled = Set(FeatureSwitch.allCases).subtracting([.breaks, .capture])
        #expect(FeatureSwitch.hiddenTabs(enabled: enabled) == [.breaks])
        let pages = FeatureSwitch.visiblePages(enabled: enabled)
        #expect(!pages.contains(.breaks) && !pages.contains(.capture))
        #expect(pages.contains(.general) && pages.contains(.island) && pages.contains(.about))
    }

    @Test func traySharedPageHidesOnlyWhenBothAreOff() {
        let noTray = Set(FeatureSwitch.allCases).subtracting([.tray])
        #expect(FeatureSwitch.visiblePages(enabled: noTray).contains(.tray))
        #expect(FeatureSwitch.hiddenTabs(enabled: noTray) == [.tray])
        let neither = noTray.subtracting([.clipboard])
        #expect(!FeatureSwitch.visiblePages(enabled: neither).contains(.tray))
    }

    @Test func enabledReadsEachSwitchsKey() {
        let enabled = FeatureSwitch.enabled { $0 != .featureAgents }
        #expect(enabled == Set(FeatureSwitch.allCases).subtracting([.agents]))
    }
}

@Suite struct HiddenTabTests {
    @Test func aHiddenTabCannotBeSelected() {
        var machine = IslandStateMachine()
        machine.hiddenTabs = [.calendar]
        machine.handle(.selectTab(.calendar), primary: nil)
        #expect(machine.selectedTab == .media)
    }

    @Test func hidingTheSelectedTabFallsBackToTheFirstVisibleOne() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.calendar), primary: nil)
        machine.hiddenTabs = [.calendar, .media]
        #expect(machine.selectedTab == .agents)
    }

    @Test func openingOnAHiddenActivitysTabKeepsAVisibleTab() {
        var machine = IslandStateMachine()
        machine.hiddenTabs = [.media]
        #expect(machine.selectedTab == .calendar)
        machine.handle(.click, primary: LiveActivity(id: "media", kind: .nowPlaying, presentation: .compactWide, startedAt: Date()))
        #expect(machine.isExpanded)
        #expect(machine.selectedTab == .calendar)
        machine.handle(.escape, primary: nil)
        machine.hiddenTabs = [.breaks]
        machine.handle(.clickChild(.screenBreak), primary: nil)
        #expect(machine.isExpanded)
        #expect(machine.selectedTab != .breaks)
    }

    @Test func aDragDoesNotForceAHiddenTray() {
        var machine = IslandStateMachine()
        machine.hiddenTabs = [.tray]
        machine.handle(.click, primary: nil)
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.selectedTab == .media)
    }
}
