import Foundation
import Testing
@testable import IslandCore

/// Grok Bot's weekly plan usage, from the cache the app keeps in
/// `~/Library/Application Support/Grok Bot/sand-client-persistence` (Isaac 2026-12-09: "can we add in grokbot usage
/// tracking as well?"). Each file there is one key, base32 encoded (lowercase, no padding) plus ".blob".
@Suite struct GrokBotUsageTests {
    let account = "google-oauth2|user_TEST"
    let otherAccount = "grok|user_OTHER"

    func fileName(_ key: String) -> String { GrokBotStore.fileName(forKey: key) }

    @Test func fileNamesAreTheKeyInLowercaseBase32() {
        // The layout file's real name on Isaac's Mac.
        #expect(fileName("sand.client.slice.ui-layout") == "onqw4zbomnwgszlooqxhg3djmnss45ljfvwgc6lpov2a")
        #expect(GrokBotStore.key(fromFileName: fileName("sand.client.slice.ui-layout") + ".blob")
                == "sand.client.slice.ui-layout")
        #expect(GrokBotStore.key(fromFileName: "not base32!.blob") == nil)
        #expect(GrokBotStore.key(fromFileName: fileName("x") + ".json") == nil)
    }

    @Test func theActiveAccountComesFromTheAccountSlot() {
        let slot = #"{"schemaVersion":1,"value":"google-oauth2|user_TEST"}"#
        #expect(GrokBotStore.activeAccount(from: Data(slot.utf8)) == account)
        #expect(GrokBotStore.activeAccount(from: Data("{}".utf8)) == nil)
    }

    @Test func theActiveAccountsCacheIsChosen() {
        let keys = [
            "sand.client.slice.account.grok%7Cuser_OTHER.weekly-usage.cache",
            "sand.client.slice.account.google-oauth2%7Cuser_TEST.weekly-usage.cache",
            "sand.client.slice.account.google-oauth2%7Cuser_TEST.usage.section-offer",
        ]
        #expect(GrokBotStore.usageKey(among: keys, activeAccount: account)
                == "sand.client.slice.account.google-oauth2%7Cuser_TEST.weekly-usage.cache")
        #expect(GrokBotStore.usageKey(among: keys, activeAccount: otherAccount)
                == "sand.client.slice.account.grok%7Cuser_OTHER.weekly-usage.cache")
    }

    @Test func anActiveAccountWithNoCacheShowsNothingRatherThanAnotherAccounts() {
        let keys = ["sand.client.slice.account.grok%7Cuser_OTHER.weekly-usage.cache"]
        #expect(GrokBotStore.usageKey(among: keys, activeAccount: account) == nil)
    }

    @Test func withNoAccountSlotTheOnlyCacheIsUsed() {
        let one = ["sand.client.slice.account.grok%7Cuser_OTHER.weekly-usage.cache", "sand.client.slice.ui-layout"]
        #expect(GrokBotStore.usageKey(among: one, activeAccount: nil)
                == "sand.client.slice.account.grok%7Cuser_OTHER.weekly-usage.cache")
        let two = one + ["sand.client.slice.account.google-oauth2%7Cuser_TEST.weekly-usage.cache"]
        #expect(GrokBotStore.usageKey(among: two, activeAccount: nil) == nil)
    }

    /// The shape of the cache on 2026-12-09 (schema 3).
    let cache = """
    {"schemaVersion":3,"value":{"kind":"present","selectedTeamId":null,"reading":{"usage":{
      "percentUsed":9.488220958570269,"nextResetMs":1797371063511,"isSandTrial":false,
      "hasNonZeroIncludedLimit":true,"isTeamSeat":false,"onDemand":null,"prepaidBalanceCents":0,
      "wouldRefuseSend":false,"grokPlanLabel":"Grok Bot Plan","unifiedPlanName":"Ultra","readForTeamId":null},
      "readAtMs":1796835844525},"expiresAtMs":1796922245059}}
    """

    @Test func theCacheGivesPercentUsedAndTheWeeklyReset() throws {
        let usage = try #require(GrokBotUsageParser.parse(Data(cache.utf8)))
        #expect(abs(usage.usedPercent - 9.488) < 0.001)
        #expect(usage.resetsAt == Date(timeIntervalSince1970: 1_797_371_063.511))
        #expect(usage.readAt == Date(timeIntervalSince1970: 1_796_835_844.525))
        #expect(usage.plan == "Ultra")
        #expect(!usage.wouldRefuseSend)
    }

    @Test func anAbsentOrUnreadableCacheIsNothing() {
        #expect(GrokBotUsageParser.parse(Data(#"{"schemaVersion":3,"value":{"kind":"absent"}}"#.utf8)) == nil)
        #expect(GrokBotUsageParser.parse(Data("garbage".utf8)) == nil)
        #expect(GrokBotUsageParser.parse(Data(#"{"schemaVersion":3,"value":{"kind":"present","reading":{"usage":{}}}}"#.utf8)) == nil)
    }

    @Test func percentUsedIsClampedToTheMeter() throws {
        let over = cache.replacingOccurrences(of: "9.488220958570269", with: "131.5")
        #expect(try #require(GrokBotUsageParser.parse(Data(over.utf8))).usedPercent == 100)
    }
}
