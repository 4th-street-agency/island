import Foundation
import IslandCore

/// A feature owns one area (media, calendar...). It starts or stops itself to match its Settings toggle.
@MainActor
protocol IslandFeature: AnyObject {
    func syncWithPrefs()
}

/// The one channel features use to talk to the island.
@MainActor
final class ActivityHub {
    var onUpdate: ((ActivityUpdate) -> Void)?
    private var tickHandlers: [(Date) -> Void] = []

    func send(_ update: ActivityUpdate) {
        onUpdate?(update)
    }

    /// Called once a second on the main thread by `AppModel`.
    func everySecond(_ handler: @escaping (Date) -> Void) {
        tickHandlers.append(handler)
    }

    func tick(_ now: Date) {
        for handler in tickHandlers { handler(now) }
    }
}
