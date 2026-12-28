import AppKit
import IslandCore

/// Posted whenever `notchOverride` changes, so the window controller can recompute metrics for the
/// current screen without waiting on a real screen-parameters or preferences change.
extension Notification.Name {
    static let islandForceNotchChanged = Notification.Name("IslandForceNotchChanged")
    /// `island://debug?displays=list`: the window manager logs its island windows (all displays, 2026-11-02).
    static let islandListDisplays = Notification.Name("IslandListDisplays")
    /// `island://debug?rail=open|close`: every edge rail opens (object: the tool to select) or, for close, every rail closes,
    /// a Top display's included (any display edge, 2026-11-18).
    static let islandRailDebug = Notification.Name("IslandRailDebug")
    /// `island://debug?rail=card&tool=<raw value>`: every edge rail opens that tool's card (object: the tool).
    static let islandRailCardDebug = Notification.Name("IslandRailCardDebug")
    /// `island://debug?rail=place&side=left|right&anchor=<0..1>`: the first edge rail runs the drop path (object: a
    /// `RailPlaceRequest`).
    static let islandRailPlaceDebug = Notification.Name("IslandRailPlaceDebug")
    /// `island://debug?rail=edge&side=left|right&y=<points>[&display=<id>]`: the rail of that display, a Top display's included (else the first
    /// edge rail, else the first rail), opens as if that edge were pushed at that height (object: a `RailEdgeRequest`).
    /// A `display=` that matches no rail does nothing.
    static let islandRailEdgeDebug = Notification.Name("IslandRailEdgeDebug")
    /// `menubar=press&id=`: presses that activity's menu bar item in process (object: the activity's id).
    static let islandMenuBarPressDebug = Notification.Name("IslandMenuBarPressDebug")
}

/// Where `rail=place` puts the first edge rail's tab; no anchor keeps its height.
struct RailPlaceRequest {
    let side: EdgeSide
    let anchor: CGFloat?
}

/// Where `rail=edge` pushes: the side and the height in points from the visible frame's top, and optionally which
/// display's rail (any display edge, 2026-11-18).
struct RailEdgeRequest {
    let side: EdgeSide
    let y: CGFloat
    let display: CGDirectDisplayID?
}

/// `island://debug?...` forces states so layouts can be checked without waiting for real events.
extension AppModel {
    static let demoIDs = ["demo.meeting", "demo.agent", "demo.agentPeek", "demo.download", "demo.hud", "demo.peek", "demo.longTitle", "demo.timer", "demo.accessory", "demo.media", "demo.breakLive"]
    static let simulatedNotch = CGSize(width: 185, height: 32)

    func handleDebugURL(_ url: URL) {
        guard url.scheme == "island", url.host == "debug",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        if let forceNotch = query["forceNotch"] {
            notchOverride = forceNotch == "on" ? Self.simulatedNotch : nil
        }
        // `onboarding=show` brings the welcome tour up without activating Island (for a capture); `close` closes it.
        switch query["onboarding"] {
        case "show": NotificationCenter.default.post(name: .islandShowOnboarding, object: false)
        case "close": NotificationCenter.default.post(name: .islandCloseOnboarding, object: nil)
        default: break
        }
        // `settings=show` orders Settings in without activating Island (for a capture), on `page` if given (a
        // `SettingsPage` raw value); `close` closes it as its close button does.
        switch query["settings"] {
        case "show":
            NotificationCenter.default.post(name: .islandShowSettingsQuietly,
                                            object: query["page"].flatMap(SettingsPage.init(rawValue:)))
        case "close": NotificationCenter.default.post(name: .islandCloseSettings, object: nil)
        default: break
        }
        // `features=off:breaks,timer` switches those features off in General > Features (`on:` back on; `on:all`).
        if let spec = query["features"], let colon = spec.firstIndex(of: ":") {
            let on = spec[..<colon] == "on"
            let names = spec[spec.index(after: colon)...].split(separator: ",").map(String.init)
            let picked = names == ["all"] ? FeatureSwitch.allCases : names.compactMap(FeatureSwitch.init(rawValue:))
            for feature in picked { Prefs.set(on, feature.prefKey) }
        }
        if let timer = query["timer"] { runTimerDebug(timer) }
        // `capture=overlay` shows the capture overlay proof on every display; `capture=close` closes it.
        // `annotate=render` writes the sample PNG; `open` and `sample` open the newest capture in the editor (`sample`
        // with one mark of every kind); `close` closes every editor without saving.
        switch query["annotate"] {
        case "render": annotate.renderSample()
        case "open", "sample":
            if let (item, _, _, _) = annotate.newestCapture() { annotate.open(item, sample: query["annotate"] == "sample") }
        case "close": annotate.closeAll()
        case "done": annotate.doneAll()
        default: break
        }
        // `tray=selectall`, `selectimage` (the first image alone), `markup` (its Markup button), `open` (a double click on the first image), `copy` and `clear` drive the
        // tray selection (for checks without a mouse).
        switch query["tray"] {
        case "selectall": tray.selectAll()
        case "selectimage":
            if let image = tray.items.first(where: \.isImageFile) { tray.click([image.id], modifiers: []) }
        case "markup": tray.markupSelection()
        case "open": if let image = tray.items.first(where: \.isImageFile) { tray.open(image) }
        case "copy": tray.copySelection()
        case "clear": tray.clearSelection()
        default: break
        }
        if query["menubar"] == "press", let id = query["id"] {
            NotificationCenter.default.post(name: .islandMenuBarPressDebug, object: id)
        }
        switch query["capture"] {
        case "overlay": CaptureOverlayController.shared.showProof()
        case "close": CaptureOverlayController.shared.close()
        case "fullscreen": capture.captureFullscreen()
        case "card": capture.showNewestCard()
        case "area": capture.startArea()
        case "window": capture.startWindow()
        // `pin` pins the app icon at 256 pt, to check pinned windows without a capture.
        case "pin": PinnedCaptures.shared.pin(image: NSApp.applicationIconImage, pointSize: CGSize(width: 256, height: 256))
        case "rect":
            // `x`, `y`, `w`, `h` in CoreGraphics global points: a fixed area without the overlay.
            if let x = query["x"].flatMap(Double.init), let y = query["y"].flatMap(Double.init),
               let w = query["w"].flatMap(Double.init), let h = query["h"].flatMap(Double.init) {
                let rect = CGRect(x: x, y: y, width: w, height: h)
                if let display = CaptureGeometry.display(containing: CGPoint(x: rect.midX, y: rect.midY),
                                                         in: CaptureEngine.displays()) {
                    capture.capture(rect: CaptureGeometry.clamp(rect, to: display), on: display)
                }
            }
        default: break
        }
        // `record=start&seconds=N` records the display under the pointer (or `x,y,w,h` an area) straight to a file in
        // the temporary folder, without the countdown or the island; `mic=0` and `audio=0` leave those out.
        // `record=toggle` starts or stops the real flow (countdown, island, tray) like ⌥⇧7; with `x,y,w,h`, an area.
        if query["record"] == "toggle" {
            if let rect = debugRect(query), !capture.recording.isActive,
               let display = CaptureGeometry.display(containing: CGPoint(x: rect.midX, y: rect.midY), in: CaptureEngine.displays()) {
                capture.recording.start(display: display, rect: CaptureGeometry.clamp(rect, to: display))
            } else {
                capture.toggleRecording()
            }
        }
        // `record=controls` shows the recording's controls card, `record=pill` the small pill (as hovering does).
        if query["record"] == "controls" { capture.recording.showControls(true) }
        if query["record"] == "pill" { capture.recording.showControls(false) }
        // `record=mic` presses the controls card's Mic button (the Mic button live check, 2026-12-28). It records the room.
        if query["record"] == "mic" { capture.recording.toggleMicrophone() }
        // `markup=ring` is live markup's shortcut during a recording, `keep` and `clear` its ring's buttons, `close` Esc;
        // `sample` draws one mark of every ring tool inside the recorded area. Nothing happens unless recording.
        if let command = query["markup"] { capture.markup.debug(command) }
        if query["record"] == "start" {
            capture.debugRecord(seconds: min(120, max(1, query["seconds"].flatMap(Double.init) ?? 5)),
                                rect: debugRect(query), microphone: query["mic"] != "0", systemAudio: query["audio"] != "0")
        }
        // `focus=Work&state=off&symbol=briefcase.fill` shows a Focus change as if the macOS banner had said it.
        if let name = query["focus"] {
            hud.showFocus(FocusChange(name: name, isOn: query["state"] != "off", symbol: query["symbol"]))
        }
        // `trackpad=slide&edge=right&from=0.3&to=0.8` feeds a synthetic one finger slide through the recognizer.
        // `from` and `to` are pad positions (0 bottom, 1 top), not levels: `from=0.3&to=0.04` drives the level to 0.
        if query["trackpad"] == "slide", let side = query["edge"], side == "left" || side == "right",
           let from = query["from"].flatMap(Double.init), let to = query["to"].flatMap(Double.init) {
            trackpad.debugSlide(edge: side == "left" ? .left : .right, from: from, to: to)
        }
        if let command = query["breaks"] { runBreaksDebug(command, seconds: query["seconds"].flatMap(Double.init), query: query) }
        // `displays=list` logs each island window's display, frame, style and whether it is active (Logger subsystem
        // com.4thstreet.island, category display).
        if query["displays"] == "list" { NotificationCenter.default.post(name: .islandListDisplays, object: nil) }
        // `rail=open` opens the edge displays' rails (on `tool=<EdgeRailTool raw value>` if given, else the first tool) and
        // holds it open until the pointer has entered and left it; `rail=close` closes every rail (for captures without moving the pointer).
        if let rail = query["rail"], rail == "open" || rail == "close" {
            NotificationCenter.default.post(name: .islandRailDebug, object: rail == "open" ? (query["tool"] ?? "") : nil)
        }
        // `rail=card&tool=media` opens that tool's card through the same path a menu command takes (the rail then waits
        // for the pointer before it closes).
        if query["rail"] == "card", let tool = query["tool"] {
            NotificationCenter.default.post(name: .islandRailCardDebug, object: tool)
        }
        // `rail=place&side=left&anchor=0.3` drops the first edge rail's tab there through the same path a drag's release
        // takes (snap animation, preferences, re-place), for checks without a pointer (Isaac 2026-11-11).
        if query["rail"] == "place", let side = query["side"].flatMap(EdgeSide.init(rawValue:)) {
            let anchor = query["anchor"].flatMap(Double.init).map { CGFloat($0) }
            NotificationCenter.default.post(name: .islandRailPlaceDebug, object: RailPlaceRequest(side: side, anchor: anchor))
        }
        // `rail=edge&side=left&y=300` opens the rail as a push against that edge at that height would (edge
        // trigger, 2026-11-17; `display=` picks any rail, a Top display's included, 2026-11-18), held open until the pointer has come and gone, for checks without a pointer.
        if query["rail"] == "edge", let side = query["side"].flatMap(EdgeSide.init(rawValue:)),
           let y = query["y"].flatMap(Double.init), y.isFinite {
            NotificationCenter.default.post(name: .islandRailEdgeDebug, object: RailEdgeRequest(side: side, y: CGFloat(y),
                                                                                         display: query["display"].flatMap { CGDirectDisplayID($0) }))
        }
        // Demos that change the drag state return that input, so it joins the batch below.
        var inputs: [IslandInput] = query["demo"].map { runDemo($0, query: query) } ?? []
        // Open or close first: opening reselects the primary activity's tab, so the requested tab must come after.
        // `.swipeDown` opens without the click-only shortcuts (for example jumping to a waiting agent's app).
        // All of this is sent as one batch (see AppModel.send([IslandInput])): publishing per input lets SwiftUI's
        // render land between them and commit the intermediate tab (the primary activity's) to screen for good.
        if query["shape"] == "expanded", !machine.isExpanded { inputs.append(.swipeDown) }
        if query["shape"] == "collapsed", machine.isExpanded { inputs.append(.escape) }
        if let tab = query["tab"].flatMap(PanelTab.init(rawValue:)) { inputs.append(.selectTab(tab)) }
        send(inputs)
    }

    /// `x`, `y`, `w`, `h` in CoreGraphics global points, when all four are there.
    private func debugRect(_ query: [String: String]) -> CGRect? {
        guard let x = query["x"].flatMap(Double.init), let y = query["y"].flatMap(Double.init),
              let w = query["w"].flatMap(Double.init), let h = query["h"].flatMap(Double.init) else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// `timer=<minutes>` starts a real countdown; `pause`, `resume`, `extend` and `cancel` drive it.
    private func runTimerDebug(_ command: String) {
        switch command {
        case "pause": utilities.pauseTimer()
        case "resume": utilities.resumeTimer()
        case "extend": utilities.extendTimer(minutes: 5)
        case "cancel": utilities.cancelTimer()
        default:
            if let minutes = Int(command) {
                utilities.startTimer(minutes: min(TimerDial.minutes.upperBound, max(TimerDial.minutes.lowerBound, minutes)))
            }
        }
    }

    /// `breaks=soon` starts the countdown in about 3 s; `now` starts a break (`&seconds=8` for a short one, 3 to
    /// 60), `end` ends it as taken, `reset` starts the count over and clears the break activities, `call` acts as if a call is on for `seconds` (10 by default), `idle` acts as if
    /// there has been no input since the idle pause time ago (real input ends it, or with `seconds`, only after that
    /// long), `live` replays the
    /// break live activity (merge, then split 1.5 s later) or, when it is not showing, a 20 s stand-in (cleared by
    /// `demo=clear`).
    private func runBreaksDebug(_ command: String, seconds: TimeInterval?, query: [String: String]) {
        // `art=<slug>` shows that landscape on the next break; `art=next` leaves the rotation to choose.
        if let art = query["art"], art != "next", BreakArt.contains(art) { BreakArtPicker.shared.forced = art }
        switch command {
        case "soon": breaks.debugSoon()
        // Debug breaks are practice: they never move the real schedule.
        case "now": breaks.startNow(duration: seconds.map { min(60, max(3, $0)) }, practice: true)
        case "end": breaks.debugEnd()
        case "reset": breaks.debugReset()
        case "idle": breaks.debugIdle(holdFor: seconds.map { min(60, max(1, $0)) })
        case "call": breaks.debugCall(for: min(60, max(1, seconds ?? 10)))
        case "muffle": breaks.debugMuffle(for: min(60, max(3, seconds ?? 10)))
        case "live":
            // Replays the real live activity (it merges into the island, then splits out again); with none showing,
            // a stand-in for it for 20 s, for when breaks are paused or off.
            // `text` (for example "45s") always shows the stand-in, with that value.
            guard query["text"] != nil || !breaks.debugReplayLive() else { break }
            let now = Date()
            hub.send(.upsert(LiveActivity(id: "demo.breakLive", kind: .screenBreak, presentation: .compact,
                                          startedAt: now, expiresAt: now.addingTimeInterval(20), title: "Next break",
                                          subtitle: query["text"] ?? "12m", symbol: IslandSymbols.screenBreak,
                                          tintHex: query["text"]?.hasSuffix("s") == true ? BreaksFeature.tintHex : nil,
                                          progress: query["text"]?.hasSuffix("s") == true ? 0.97 : 0.4,
                                          priority: BreaksFeature.livePriority, ongoing: true, preferSideCircle: true)))
        default: break
        }
    }

    /// `demo=airpods` also takes `pid` (a product ID, AirPods Pro 3 by default) and `banner=off` (Island's own render
    /// instead of macOS's banner loop). `demo=call&minutes=12` adds the rail's stand-in call; `demo=clear` clears it
    /// with the other demos.
    private func runDemo(_ name: String, query: [String: String]) -> [IslandInput] {
        let now = Date()
        let until = now.addingTimeInterval(20)
        let activity: LiveActivity?
        switch name {
        case "meeting":
            activity = LiveActivity(id: "demo.meeting", kind: .meeting, presentation: .compactWide, startedAt: now,
                                    expiresAt: until, title: "Design review", subtitle: "in 4 min",
                                    symbol: "video.fill", tintHex: "#FF9F0A")
        case "agent":
            hub.send(.upsert(LiveActivity(id: "demo.agentPeek", kind: .agentWaiting, presentation: .peek, startedAt: now,
                                          expiresAt: now.addingTimeInterval(4), title: "Island needs you",
                                          subtitle: "Claude needs your permission to use Bash",
                                          symbol: "hand.raised.fill", tintHex: "#FF5FA2", priority: 91)))
            activity = LiveActivity(id: "demo.agent", kind: .agentWaiting, presentation: .compact, startedAt: now,
                                    expiresAt: until, subtitle: "Needs you",
                                    symbol: "hand.raised.fill", tintHex: "#FF5FA2")
        case "download":
            activity = LiveActivity(id: "demo.download", kind: .download, presentation: .compact, startedAt: now,
                                    expiresAt: until, symbol: "arrow.down", tintHex: "#64D2FF", progress: 0.42)
        case "hud":
            activity = LiveActivity(id: "demo.hud", kind: .hud, presentation: .compactWide, startedAt: now,
                                    expiresAt: until, title: "Volume", symbol: "speaker.wave.2.fill", progress: 0.6)
        case "airpods":
            activity = LiveActivity(id: "demo.accessory", kind: .accessory, presentation: .compact, startedAt: now,
                                    expiresAt: until, title: "AirPods Pro", subtitle: "L 80% · R 76% · Case 99%",
                                    symbol: "airpodspro", tintHex: AccessoryAnnouncement.ringTintHex(level: 76), progress: 0.76,
                                    videoName: AccessoryVideoFrames.video(
                                        productID: query["pid"] ?? "0x2027", name: "AirPods Pro",
                                        maxColor: Prefs.string(.airPodsMaxColor), banners: query["banner"] != "off"))
        case "peek":
            activity = LiveActivity(id: "demo.peek", kind: .charging, presentation: .peek, startedAt: now,
                                    expiresAt: until, title: "Charging", subtitle: "82%",
                                    symbol: "bolt.fill", tintHex: "#34C759")
        case "longtitle":
            // A title too long for its pill: scrolls or collapses to the symbol, per Settings (`island.longTitles`).
            activity = LiveActivity(id: "demo.longTitle", kind: .agentWaiting, presentation: .peek, startedAt: now,
                                    expiresAt: until, title: "Claude needs your approval to run the database migration",
                                    subtitle: "Island", symbol: "hand.raised.fill", tintHex: "#FF5FA2")
        case "timer":
            activity = LiveActivity(id: "demo.timer", kind: .timer, presentation: .compact, startedAt: now,
                                    expiresAt: until, subtitle: "4:59", symbol: "timer", tintHex: "#FF9F0A")
        case "dropzone":
            // As if something were being dragged toward the island, for 20 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                MainActor.assumeIsolated { self?.send(.dragEnded) }
            }
            return [.dragStarted]
        case "media":
            // The panel's demo track, plus its capsule, so it can split another ongoing activity into the child.
            media.showDemo()
            activity = LiveActivity(id: "demo.media", kind: .nowPlaying, presentation: .compact, startedAt: now,
                                    expiresAt: until)
        case "call":
            // A stand-in call for the rail's call ring, `minutes` from now (12 by default, 0 to 1440), for 20 s
            // (rail rings, 2026-11-13). Only the rail sees it.
            let minutes = query["minutes"].flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil } ?? 12
            calendar.showDemoCall(startsIn: min(1440, max(0, minutes)) * 60)
            activity = nil
        case "clear":
            media.clearDemo()
            calendar.clearDemoCall()
            for id in Self.demoIDs { hub.send(.remove(id: id)) }
            return [.dragEnded]
        default:
            activity = nil
        }
        if let activity { hub.send(.upsert(activity)) }
        return []
    }
}
