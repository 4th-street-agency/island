import Foundation
import Testing
@testable import IslandCore

/// The Settings window's sidebar (2026-10-01): thirteen pages in a fixed order, and every preference owned by one.
@Suite struct SettingsPageTests {
    @Test func pagesRunInTheSidebarOrder() {
        #expect(SettingsPage.allCases == [.general, .island, .nowPlaying, .calendar, .agents, .breaks, .timer, .tray,
                                          .capture, .hud, .trackpad, .power, .about])
        #expect(SettingsPage.allCases.map(\.title) == [
            "General", "Island", "Now Playing", "Calendar", "Agents", "Breaks", "Timer and keep awake",
            "Tray and clipboard", "Capture", "Volume and brightness", "Trackpad", "Power and AirPods", "About",
        ])
    }

    @Test func everyPageHasAnIconATintAndOneSentence() {
        for page in SettingsPage.allCases {
            #expect(!page.symbol.isEmpty)
            #expect(page.tintHex.hasPrefix("#") && page.tintHex.count == 7)
            if page == .trackpad {
                // Labels only: the Trackpad page has no summary.
                #expect(page.summary.isEmpty)
            } else {
                #expect(page.summary.hasSuffix("."))
                #expect(page.summary.filter { $0 == "." }.count == 1, "\(page) summary is one sentence")
            }
        }
        #expect(SettingsPage.breaks.symbol == IslandSymbols.screenBreak)
    }

    @Test func trackpadKeysUseTheirPrefix() {
        for key in SettingsPage.trackpad.controlKeys {
            #expect(key.rawValue.hasPrefix("trackpad."), "\(key)")
        }
        #expect(SettingsPage.trackpad.controlKeys.count == 9)
    }

    @Test func oldSensitivityKeyIsGone() {
        #expect(PrefKey(rawValue: "trackpad.sensitivity") == nil)
    }

    @Test func eachCaptureActionHasItsShortcutKey() {
        #expect(CaptureAction.allCases.map(PrefKey.captureShortcut(for:)) == [
            .captureShortcutFullscreen, .captureShortcutArea, .captureShortcutMenu, .captureShortcutRetake,
            .captureShortcutRecord, .captureShortcutMarkup,
        ])
    }

    @Test func noTextUsesDashes() {
        for page in SettingsPage.allCases {
            for text in [page.title, page.summary] {
                #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "\(page): \(text)")
            }
        }
    }

    @Test func everyPreferenceBelongsToAPage() {
        for key in PrefKey.allCases {
            #expect(SettingsPage.allCases.contains(SettingsPage.placement(of: key).page), "\(key)")
        }
        // Every page but About has something to change.
        for page in SettingsPage.allCases where page != .about {
            #expect(!page.controlKeys.isEmpty, "\(page) has no controls")
        }
        #expect(SettingsPage.about.controlKeys.isEmpty)
    }

    @Test func eachControlIsOnThePageThatOwnsItsFeature() {
        let expected: [SettingsPage: Set<PrefKey>] = [
            .general: [.display, .placements, .hideInFullScreen, .hideFromScreenCapture, .welcome, .menuBarIcon,
                       .railRings, .featureNowPlaying, .featureCalendar, .featureAgents, .featureBreaks, .featureTimer,
                       .featureTray, .featureClipboard, .featureCapture, .featureHUD, .featureTrackpad, .featurePower],
            .island: [.expandOnHover, .hoverDelay, .contrastOutline, .glassPanel, .longTitles],
            .nowPlaying: [.mediaEnabled, .mediaPeekOnChange],
            .calendar: [.calendarEnabled, .calendarLeadMinutes, .calendarHidden],
            .agents: [.claudeEnabled, .codexEnabled, .cursorEnabled, .antigravityEnabled, .grokBotEnabled,
                      .agentsDoneNotice],
            .breaks: [.breaksEnabled, .breaksInterval, .breaksShortDuration, .breaksLongEnabled, .breaksLongEvery,
                      .breaksLongDuration, .breaksEnforcement, .breaksSnoozesPerDay, .breaksDoubleEscapeSkips,
                      .breaksWaitForTyping, .breaksSmartPauseMeetings, .breaksSmartPauseFullScreen,
                      .breaksAwayMinutes, .breaksIdlePauseMinutes, .breaksSmartPauseCalendar, .breaksNotCallApps,
                      .breaksMusic, .breaksLiveActivity, .breaksCountdownLead, .breaksOvertimeNudge,
                      .breaksSoundStart, .breaksSoundEnd, .breaksMessage, .breaksBackground, .breaksArtZoom,
                      .breaksPointerCountdown, .breaksPhotosSource, .breaksPhotosAlbum],
            .timer: [.timerDefaultMinutes],
            .tray: [.screenshotsToTray, .downloadsEnabled, .dropWhileDragging, .clipboardEnabled,
                    .clipboardRetentionDays, .clipboardIgnoredApps],
            .capture: [.captureShortcutFullscreen, .captureShortcutArea, .captureShortcutMenu, .captureShortcutRetake,
                       .captureFreeze, .captureWindowShadow, .captureHideDesktopIcons, .captureCopy, .captureCardSeconds,
                       .captureSaveFolder, .captureShortcutRecord, .captureRecordMicrophone,
                       .captureRecordSystemAudio, .captureRecordCamera, .captureShortcutMarkup],
            .hud: [.hudEnabled, .hudHideSystem, .hudShowFocus],
            .trackpad: [.trackpadVolume, .trackpadBrightness, .trackpadTapPlayPause, .trackpadTapMute,
                        .trackpadEdgeWidth, .trackpadPressFirmness,
                        .trackpadLayoutTwo, .trackpadLayoutThree, .trackpadLayoutFour],
            .power: [.powerAlerts, .lowBatteryThreshold, .accessoriesEnabled, .airPodsMaxColor],
            .about: [],
        ]
        for page in SettingsPage.allCases {
            #expect(Set(page.controlKeys) == expected[page], "\(page)")
        }
    }

    /// State Island keeps for itself, and tuning without a control: owned by a page, never shown on it.
    @Test func storedStateHasNoControl() {
        let stored = PrefKey.allCases.filter { !SettingsPage.placement(of: $0).hasControl }
        #expect(Set(stored) == [
            .breaksIdleStop, .breaksTypingQuiet, .breaksTypingMaxWait, .breaksSmartPauseCooldown,
            .breaksStateDay, .breaksStateSnoozes, .breaksStateSkipped, .breaksStatePausedUntil, .breaksStateFocus,
            .breaksStateNumber, .breaksStateLastTaken, .breaksStateMisses, .breaksStateSavedAt,
            .onboardingCompleted, .heldPermissions, .captureLastArea, .annotateLastTool, .annotateStyles, .breaksArtQueue, .breaksPhotosRotation, .breaksMufflePermission, .breaksPauseMedia, .captureBubbleOrigin,
            .captureMarkupTool, .captureMarkupColor, .captureMarkupKeep,
            .displayName, .edgeAnchors,
        ])
        // Set by dragging the rail's tab, not by a control (Isaac 2026-11-11).
        #expect(SettingsPage.placement(of: .edgeAnchors) == .stored(.general))
        #expect(SettingsPage.placement(of: .breaksStateFocus) == .stored(.breaks))
        #expect(SettingsPage.placement(of: .onboardingCompleted) == .stored(.general))
        #expect(SettingsPage.placement(of: .displayName) == .stored(.general))
    }
}
