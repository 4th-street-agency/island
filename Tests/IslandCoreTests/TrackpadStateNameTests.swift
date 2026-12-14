import Foundation
import Testing
@testable import IslandCore

// TEMPORARY diagnostics (2026-12-13 live bug): revert with the diagnostics commit.
@Suite("Trackpad state name") struct TrackpadStateNameTests {
    private func f(_ t: Double, _ contacts: (Int32, Double, Double)...) -> TrackpadFrame {
        TrackpadFrame(contacts: contacts.map { TrackpadContact(id: $0.0, x: $0.1, y: $0.2, size: 8) }, time: t)
    }

    @Test func namesFollowTheState() {
        var r = TrackpadGestureRecognizer(options: .defaults)
        #expect(r.stateName == "idle")
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        #expect(r.stateName == "slideCandidate")
        _ = r.handle(f(0.01, (1, 0.96, 0.44)))
        #expect(r.stateName == "sliding")
        _ = r.handle(f(0.02, (1, 0.96, 0.50), (2, 0.5, 0.5)))
        #expect(r.stateName == "blocked")
        _ = r.handle(f(0.03))
        #expect(r.stateName == "idle")
    }
}
