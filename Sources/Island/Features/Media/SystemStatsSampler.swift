import Foundation
import Darwin
import IslandCore

/// CPU and memory readings for the glance card. It samples only while `setActive(true)`, which the app model
/// drives from "panel expanded on the Now Playing tab": nothing runs (no timer, no mach calls) otherwise.
@MainActor
final class SystemStatsSampler: ObservableObject {
    struct Reading: Equatable {
        var cpuPercent: Double = 0
        var memoryUsed: UInt64 = 0
        var memoryFraction: Double = 0
    }

    /// One value, published once per sample, so a tick redraws the card once.
    @Published private(set) var reading = Reading()

    private var timer: Timer?
    private var firstSample: DispatchWorkItem?
    private var lastTicks: CPUTicks?
    private let physicalMemory = ProcessInfo.processInfo.physicalMemory

    func setActive(_ active: Bool) {
        if active, timer == nil {
            start()
        } else if !active, timer != nil {
            stop()
        }
    }

    private func start() {
        // Baseline for the first CPU delta. No CPU value is published from it: the window would be
        // microseconds wide, so the previous reading stays up until the first real delta at 0.5 s.
        lastTicks = Self.cpuTicks()
        sample(includingCPU: false)
        // A first CPU reading shortly after opening, then every 2 s.
        let first = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sample(includingCPU: true) } }
        firstSample = first
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: first)
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample(includingCPU: true) }
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        firstSample?.cancel()
        firstSample = nil
        lastTicks = nil
    }

    private func sample(includingCPU: Bool) {
        var next = reading
        if includingCPU, let now = Self.cpuTicks() {
            if let lastTicks { next.cpuPercent = CPUUsage.percent(from: lastTicks, to: now) }
            lastTicks = now
        }
        if let used = Self.memoryUsedBytes() {
            next.memoryUsed = used
            next.memoryFraction = MemoryUsage.fraction(used: used, total: physicalMemory)
        }
        // Whole-percent CPU and 0.1 GB memory are all the card shows; skip the redraw when neither moved.
        if Self.displayed(next) != Self.displayed(reading) { reading = next }
    }

    private static func displayed(_ reading: Reading) -> [String] {
        ["\(Int(reading.cpuPercent.rounded()))", MemoryUsage.gigabytes(reading.memoryUsed)]
    }

    /// Tick totals across every core.
    static func cpuTicks() -> CPUTicks? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        var totals = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        let stride = Int(CPU_STATE_MAX)
        for cpu in 0..<Int(cpuCount) {
            totals.user += UInt64(UInt32(bitPattern: info[cpu * stride + Int(CPU_STATE_USER)]))
            totals.system += UInt64(UInt32(bitPattern: info[cpu * stride + Int(CPU_STATE_SYSTEM)]))
            totals.idle += UInt64(UInt32(bitPattern: info[cpu * stride + Int(CPU_STATE_IDLE)]))
            totals.nice += UInt64(UInt32(bitPattern: info[cpu * stride + Int(CPU_STATE_NICE)]))
        }
        return totals
    }

    static func memoryUsedBytes() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return MemoryUsage.usedBytes(internal: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
                                     wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
                                     pageSize: UInt64(vm_kernel_page_size))
    }
}
