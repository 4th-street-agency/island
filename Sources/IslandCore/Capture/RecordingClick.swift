/// What a click on the recording's activity does, by where it was clicked.
public enum RecordingClick: Equatable, Sendable {
    public enum Source: Sendable { case island, menuBar }

    /// Stops and keeps the recording, or cancels its countdown.
    case stop
    /// Opens the controls card in the top island.
    case showControls
    /// The controls card shows: its own buttons take their clicks.
    case leave

    /// The menu bar item always stops (Isaac 2026-12-22: "I can't stop it in the menu bar with the recording icon").
    /// It used to open the controls card, which only a top island draws: on a rail only display nothing happened.
    public static func make(from source: Source, isRecording: Bool, controlsShown: Bool) -> RecordingClick {
        if source == .menuBar { return .stop }
        if controlsShown { return .leave }
        return isRecording ? .showControls : .stop
    }
}
