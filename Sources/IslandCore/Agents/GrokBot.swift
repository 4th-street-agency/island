import Foundation

/// Grok Bot's weekly plan usage as the app last cached it (Isaac 2026-12-09). Grok Bot refreshes the cache itself
/// while it runs; Island only reads it.
public struct GrokBotUsage: Equatable, Sendable {
    public var usedPercent: Double
    public var resetsAt: Date
    public var readAt: Date
    public var plan: String?
    /// Grok Bot would refuse to send a message (the limit is spent and nothing else pays).
    public var wouldRefuseSend: Bool

    public init(usedPercent: Double, resetsAt: Date, readAt: Date, plan: String?, wouldRefuseSend: Bool) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.readAt = readAt
        self.plan = plan
        self.wouldRefuseSend = wouldRefuseSend
    }
}

public enum GrokBotUsageParser {
    /// The `weekly-usage.cache` file: `{"value":{"kind":"present","reading":{"usage":{...},"readAtMs":...}}}`.
    public static func parse(_ data: Data) -> GrokBotUsage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object["value"] as? [String: Any], value["kind"] as? String == "present",
              let reading = value["reading"] as? [String: Any],
              let usage = reading["usage"] as? [String: Any],
              let used = (usage["percentUsed"] as? NSNumber)?.doubleValue,
              let reset = (usage["nextResetMs"] as? NSNumber)?.doubleValue else { return nil }
        let readAt = (reading["readAtMs"] as? NSNumber)?.doubleValue ?? 0
        return GrokBotUsage(usedPercent: min(100, max(0, used)), resetsAt: Date(timeIntervalSince1970: reset / 1000),
                            readAt: Date(timeIntervalSince1970: readAt / 1000),
                            plan: usage["unifiedPlanName"] as? String,
                            wouldRefuseSend: usage["wouldRefuseSend"] as? Bool ?? false)
    }
}

/// Grok Bot's `sand-client-persistence` folder: one file per key, named by the key in lowercase base32 without
/// padding, plus ".blob". Account keys carry the account id percent-encoded ("google-oauth2%7Cuser_...").
public enum GrokBotStore {
    public static let accountSlotKey = "sand.client.slice.client-meta.account-slot"
    static let accountPrefix = "sand.client.slice.account."
    static let usageSuffix = ".weekly-usage.cache"
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567".utf8)

    public static func fileName(forKey key: String) -> String {
        var out = [UInt8]()
        var buffer = 0, bits = 0
        for byte in key.utf8 {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                out.append(alphabet[(buffer >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { out.append(alphabet[(buffer << (5 - bits)) & 31]) }
        return String(decoding: out, as: UTF8.self)
    }

    /// The key a ".blob" file holds, or nil for any other file.
    public static func key(fromFileName name: String) -> String? {
        guard name.hasSuffix(".blob") else { return nil }
        var bytes = [UInt8]()
        var buffer = 0, bits = 0
        for char in name.dropLast(5).lowercased().utf8 {
            guard let value = alphabet.firstIndex(of: char) else { return nil }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                bytes.append(UInt8((buffer >> (bits - 8)) & 0xFF))
                bits -= 8
            }
            buffer &= (1 << bits) - 1
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    /// The account the app has open, from the account slot file (`{"value":"google-oauth2|user_..."}`).
    public static func activeAccount(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["value"] as? String
    }

    /// The open account's usage cache. With no slot, the only cache there is; never another account's.
    public static func usageKey(among keys: [String], activeAccount: String?) -> String? {
        let caches = keys.filter { $0.hasPrefix(accountPrefix) && $0.hasSuffix(usageSuffix) }
        guard let activeAccount else { return caches.count == 1 ? caches[0] : nil }
        return caches.first { key in
            let account = key.dropFirst(accountPrefix.count).dropLast(usageSuffix.count)
            return String(account).removingPercentEncoding == activeAccount
        }
    }
}
