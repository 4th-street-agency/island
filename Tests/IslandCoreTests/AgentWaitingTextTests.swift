import Foundation
import Testing
@testable import IslandCore

@Suite struct AgentWaitingTextTests {
    func waiting(_ title: String) -> AgentSession {
        AgentSession(id: title, source: .claude, title: title, state: .waiting("x"), updatedAt: .distantPast)
    }

    @Test func oneWaitingSessionIsNamed() {
        #expect(AgentWaitingText.pill(for: [waiting("Island")]) == "Island needs you")
    }

    @Test func aLongTitleIsTrimmedToFit() {
        let text = AgentWaitingText.pill(for: [waiting("Island, agent-ad74b87b5cdc11c57")])
        #expect(text == "Island, agent… needs you")
        #expect(text.count <= AgentWaitingText.maxLength)
    }

    @Test func severalWaitingSessionsAreCounted() {
        #expect(AgentWaitingText.pill(for: [waiting("Island"), waiting("Notch")]) == "2 need you")
        #expect(AgentWaitingText.pill(for: [waiting("a"), waiting("b"), waiting("c")]) == "3 need you")
    }

    @Test func noWaitingSessionsFallBackToThePlainText() {
        #expect(AgentWaitingText.pill(for: []) == "Needs you")
    }
}
