import SwiftUI
import IslandCore

/// Screen breaks (spec 5.1). Lengths are stored in seconds; the page shows minutes where that reads better.
struct BreaksSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.breaksEnabled.rawValue) private var enabled = true
    @AppStorage(PrefKey.breaksInterval.rawValue) private var interval = 1200.0
    @AppStorage(PrefKey.breaksShortDuration.rawValue) private var shortDuration = 45.0
    @AppStorage(PrefKey.breaksLongEnabled.rawValue) private var longEnabled = true
    @AppStorage(PrefKey.breaksLongEvery.rawValue) private var longEvery = 4
    @AppStorage(PrefKey.breaksLongDuration.rawValue) private var longDuration = 180.0
    @AppStorage(PrefKey.breaksEnforcement.rawValue) private var enforcement = BreakEnforcement.balanced.rawValue
    @AppStorage(PrefKey.breaksSnoozesPerDay.rawValue) private var snoozes = 0
    @AppStorage(PrefKey.breaksDoubleEscapeSkips.rawValue) private var doubleEscape = true
    @AppStorage(PrefKey.breaksWaitForTyping.rawValue) private var waitForTyping = true
    @AppStorage(PrefKey.breaksSmartPauseMeetings.rawValue) private var meetings = true
    @AppStorage(PrefKey.breaksSmartPauseFullScreen.rawValue) private var fullScreen = false
    @AppStorage(PrefKey.breaksSmartPauseCalendar.rawValue) private var calendarCalls = true
    @AppStorage(PrefKey.breaksMusic.rawValue) private var music = ""
    @AppStorage(PrefKey.breaksMufflePermission.rawValue) private var mufflePermission = ""
    @AppStorage(PrefKey.breaksCountdownLead.rawValue) private var lead = 10.0
    @AppStorage(PrefKey.breaksOvertimeNudge.rawValue) private var overtime = true
    @AppStorage(PrefKey.breaksLiveActivity.rawValue) private var live = true
    @AppStorage(PrefKey.breaksPointerCountdown.rawValue) private var pointerCountdown = true
    @AppStorage(PrefKey.breaksAwayMinutes.rawValue) private var awayMinutes = 5
    @AppStorage(PrefKey.breaksIdlePauseMinutes.rawValue) private var idleMinutes = 2
    @AppStorage(PrefKey.breaksSoundStart.rawValue) private var soundStart = false
    @AppStorage(PrefKey.breaksSoundEnd.rawValue) private var soundEnd = false
    @AppStorage(PrefKey.breaksMessage.rawValue) private var message = "Look at something far away"
    @AppStorage(PrefKey.breaksBackground.rawValue) private var background = BreakBackground.prefDefault.rawValue
    @AppStorage(PrefKey.breaksArtZoom.rawValue) private var zoom = true
    /// What Test the muffle last said, in place of the permission caption ("Play some music first").
    @State private var muffleNote: String?

    var body: some View {
        SettingsPageView(page: .breaks) {
            BreaksSettingsPreview(model: model, breaks: model.breaks, enabled: enabled, interval: interval,
                                  shortDuration: shortDuration, live: live, lead: lead, message: message,
                                  background: background)
        } content: {
            SettingsGroup {
                ToggleRow(title: "Screen breaks", isOn: $enabled)
            }
            Group {
                SettingsGroup(title: "Schedule") {
                    StepperRow(title: "Show breaks after", value: BreakText.duration(interval),
                               number: minutes($interval), range: 5...90)
                    StepperRow(title: "Break duration", value: BreakText.duration(shortDuration),
                               number: $shortDuration, range: 15...300, step: 15)
                }
                SettingsGroup(title: "Long breaks") {
                    ToggleRow(title: "Take a long break now and then", isOn: $longEnabled)
                    Group {
                        StepperRow(title: "Every", value: "\(ordinal(longEvery)) break", number: $longEvery, range: 2...10)
                        StepperRow(title: "Long break duration", value: BreakText.duration(longDuration),
                                   number: minutes($longDuration), range: 1...15)
                    }
                    .disabled(!longEnabled)
                }
                SettingsGroup(title: "Skipping") {
                    SettingsRow(title: "How hard to skip", caption: enforcementHelp) {
                        Picker("How hard to skip", selection: $enforcement) {
                            Text("Casual").tag(BreakEnforcement.casual.rawValue)
                            Text("Balanced").tag(BreakEnforcement.balanced.rawValue)
                            Text("Hardcore").tag(BreakEnforcement.hardcore.rawValue)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    PickerRow(title: "Snoozes per day", caption: "Snoozing a break that is due or on screen uses one. Planning ahead on the Breaks page does not.",
                              selection: $snoozes) {
                        ForEach([1, 2, 3, 5, 10], id: \.self) { Text("\($0)").tag($0) }
                        Text("Unlimited").tag(0)
                    }
                    ToggleRow(title: "Press Escape twice to skip", isOn: $doubleEscape)
                }
                SettingsGroup(title: "Smart pause") {
                    ToggleRow(title: "Wait for me to finish typing or dragging", isOn: $waitForTyping)
                    ToggleRow(title: "Pause during meetings and calls",
                              caption: "While an app uses the microphone or the camera.", isOn: $meetings)
                    ToggleRow(title: "Also pause during calendar meetings with a join link",
                              caption: "Catches a muted call with the camera off. Only meetings with other people that you accepted or organized, up to 4 hours long.",
                              isOn: $calendarCalls)
                        .disabled(!meetings)
                    ToggleRow(title: "Pause while a full screen app is in front",
                              caption: "For up to 60 minutes at a time. After that, breaks count again.", isOn: $fullScreen)
                }
                AppListEditor(key: .breaksNotCallApps, title: "Never count as a call",
                              caption: "Dictation and voice assistants use the microphone without being on a call.")
                    .disabled(!meetings)
                SettingsGroup(title: "Time away") {
                    PickerRow(title: "Pause when idle for",
                              caption: "No keyboard or mouse input this long pauses the countdown, with a notification. It carries on when you are back.",
                              selection: $idleMinutes) {
                        ForEach([2, 3, 5], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    PickerRow(title: "Count time away as a break after",
                              caption: "Time away is the display or Mac asleep, the screen locked, or 10 minutes with no input. Away this long starts the countdown over, or counts as a break once half the interval has passed.",
                              selection: $awayMinutes) {
                        ForEach([2, 3, 5, 10], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                }
                SettingsGroup(title: "Before and after a break") {
                    ToggleRow(title: "Show the countdown in the island",
                              caption: "Minutes to your next break, beside the island or in it, while you focus.", isOn: $live)
                    PickerRow(title: "Countdown before a break", selection: $lead) {
                        Text("Off").tag(0.0)
                        ForEach([5.0, 10.0, 15.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                    }
                    ToggleRow(title: "Show the countdown next to the pointer",
                              caption: "The seconds to a break, beside the pointer, during that countdown.", isOn: $pointerCountdown)
                        .disabled(lead == 0)
                    ToggleRow(title: "Nudge me after breaks in a row are skipped", isOn: $overtime)
                    PickerRow(title: "During a break, music", selection: musicChoice) {
                        ForEach(BreakMusic.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if musicChoice.wrappedValue == .muffle {
                        SettingsRow(title: "System audio", caption: muffleNote ?? muffleCaption) {
                            HStack(spacing: 8) {
                                // Brings up the macOS prompt here, rather than under the first muffled break.
                                Button("Test the muffle") {
                                    muffleNote = BreakMusicPolicy.muffleTestNote(started: model.breaks.testMuffle())
                                }
                                Button("Open Privacy & Security") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            }
                        }
                    }
                }
                SettingsGroup(title: "Break screen") {
                    PickerRow(title: "Break background", selection: $background) {
                        ForEach(BreakBackground.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                    ToggleRow(title: "Slowly zoom the landscape", caption: "Off keeps the image still.", isOn: $zoom)
                        .disabled(background != BreakBackground.landscapes.rawValue)
                }
                SettingsGroup(title: "Sounds") {
                    ToggleRow(title: "Play a sound when a break starts", isOn: $soundStart)
                    ToggleRow(title: "Play a sound when a break ends", isOn: $soundEnd)
                }
                SettingsGroup(title: "Break message") {
                    SettingsRow(title: "Message",
                                caption: "Shown on the break screen. Long breaks always ask you to stand up and stretch.") {
                        TextField("Message", text: $message, prompt: Text("Look at something far away"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 260)
                    }
                }
            }
            .disabled(!enabled)
        }
    }

    /// Seconds stored, minutes shown.
    private func minutes(_ seconds: Binding<Double>) -> Binding<Int> {
        Binding(get: { Int((seconds.wrappedValue / 60).rounded()) }, set: { seconds.wrappedValue = Double($0) * 60 })
    }

    private func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
        return "\(n)\(suffix)"
    }

    private var enforcementHelp: String {
        switch BreakEnforcement(rawValue: enforcement) ?? .balanced {
        case .casual: return "Skip is there from the start."
        case .balanced: return "Skip appears after 5 seconds."
        case .hardcore: return "No Skip button. Snoozes still work until they run out."
        }
    }

    /// The stored choice, or what the old pause switch carries over to until one is made.
    private var musicChoice: Binding<BreakMusic> {
        Binding(get: { BreakMusic.setting(stored: music,
                                          legacyPauseMedia: UserDefaults.standard.object(forKey: PrefKey.breaksPauseMedia.rawValue) as? Bool) },
                set: { music = $0.rawValue })
    }

    private var muffleCaption: String {
        switch mufflePermission {
        case "allowed": return "Allowed. Music goes quiet and muffled for the break, then comes back."
        case "denied": return "Not allowed, breaks pause music instead."
        default: return "macOS asks the first time music is muffled. Test the muffle to answer it now."
        }
    }
}
