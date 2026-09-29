import Foundation

/// Cumulative CPU tick counters, summed over every core (`host_processor_info`).
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public enum CPUUsage {
    /// Busy share of the ticks that elapsed between two snapshots, 0 to 100. A counter that went backwards
    /// counts as no progress instead of wrapping.
    public static func percent(from old: CPUTicks, to new: CPUTicks) -> Double {
        func delta(_ new: UInt64, _ old: UInt64) -> UInt64 { new > old ? new - old : 0 }
        let busy = delta(new.user, old.user) + delta(new.system, old.system) + delta(new.nice, old.nice)
        let total = busy + delta(new.idle, old.idle)
        guard total > 0 else { return 0 }
        return min(100, Double(busy) / Double(total) * 100)
    }
}

public enum MemoryUsage {
    /// Activity Monitor's "Memory Used": app memory (anonymous pages minus purgeable) plus wired plus compressed.
    public static func usedPages(internal internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64) -> UInt64 {
        let app = internalPages > purgeable ? internalPages - purgeable : 0
        return app + wired + compressed
    }

    public static func usedBytes(internal internalPages: UInt64, purgeable: UInt64, wired: UInt64,
                                 compressed: UInt64, pageSize: UInt64) -> UInt64 {
        usedPages(internal: internalPages, purgeable: purgeable, wired: wired, compressed: compressed) * pageSize
    }

    /// Share of the bar to fill, clamped to 0...1.
    public static func fraction(used: UInt64, total: UInt64) -> Double {
        guard total > 0 else { return 0 }
        return min(1, Double(used) / Double(total))
    }

    /// 14 GiB -> "14.0 GB", the way Activity Monitor labels it.
    public static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}

public enum GlanceText {
    /// "Off", "Until stopped", or the time left ("42 min left", "1 hr 12 min left").
    public static func keepAwake(on: Bool, until: Date?, now: Date) -> String {
        guard on else { return "Off" }
        guard let until else { return "Until stopped" }
        let minutes = max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min left" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr left" : "\(hours) hr \(rest) min left"
    }

    /// "in 18 min" while it is within the hour, "Now" once it has started, its start time beyond that.
    public static func upNext(start: Date, now: Date) -> String {
        let seconds = start.timeIntervalSince(now)
        if seconds <= 0 { return "Now" }
        if seconds <= 3600 { return CountdownText.until(start, now: now) }
        return start.formatted(date: .omitted, time: .shortened)
    }
}
