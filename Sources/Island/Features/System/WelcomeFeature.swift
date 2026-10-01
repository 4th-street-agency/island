import AppKit
import IslandCore

/// A short hello at launch and every time the screen unlocks.
@MainActor
final class WelcomeFeature: IslandFeature {
    private let hub: ActivityHub
    private var unlockObserver: NSObjectProtocol?
    private var greetedAtLaunch = false

    init(hub: ActivityHub) {
        self.hub = hub
    }

    func syncWithPrefs() {
        guard Prefs.bool(.welcome) else {
            if let unlockObserver { DistributedNotificationCenter.default().removeObserver(unlockObserver) }
            unlockObserver = nil
            return
        }
        if !greetedAtLaunch {
            greetedAtLaunch = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                MainActor.assumeIsolated { self?.greet() }
            }
        }
        if unlockObserver == nil {
            unlockObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.greet() } }
        }
    }

    private func greet() {
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        // Short forms, so the greeting and a first name fit the notch pill's left ear.
        let greeting = hour < 12 ? "Morning" : (hour < 18 ? "Afternoon" : "Evening")
        let firstName = NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
        hub.send(.upsert(LiveActivity(
            id: "welcome", kind: .notice, presentation: .peek, startedAt: now, expiresAt: now.addingTimeInterval(3),
            title: "\(greeting), \(firstName)",
            subtitle: now.formatted(.dateTime.weekday(.wide).day().month(.wide)),
            symbol: hour < 18 ? "sun.max.fill" : "moon.stars.fill", tintHex: "#FFD60A")))
    }
}
