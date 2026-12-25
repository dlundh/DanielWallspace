import Darwin
import Foundation

/// Decides when the Mac counts as busy. Needs sustained load to start and sustained calm to stop,
/// so short spikes don't make the wallpaper stutter.
struct BusyRule {
    static let interval = 5.0
    private(set) var busy = false
    private var streak = 0

    /// `load` is the share of all processor cores in use, 0 to 1.
    mutating func add(_ load: Double) {
        let crossing = busy ? load < 0.45 : load > 0.70
        streak = crossing ? streak + 1 : 0
        if streak >= 4 { busy.toggle(); streak = 0 }   // about 20 seconds
    }
}

@MainActor
final class LoadMonitor {
    private(set) var rule = BusyRule()
    private var timer: Timer?
    private var last: (used: UInt64, total: UInt64)?
    private let host = mach_host_self()
    var onChange: (() -> Void)?

    var isHot: Bool { [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) }

    func run(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate(); timer = nil
        rule = BusyRule(); last = nil
        guard on else { return }
        let t = Timer(timeInterval: BusyRule.interval, repeats: true) { [weak self] _ in Task { @MainActor in self?.sample() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sample()
    }

    private func sample() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return }
        let t = info.cpu_ticks   // user, system, idle, nice
        let used = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), total = used + UInt64(t.2)
        defer { last = (used, total) }
        guard let last, total > last.total, used >= last.used else { return }
        let was = rule.busy
        rule.add(Double(used - last.used) / Double(total - last.total))
        if rule.busy != was { onChange?() }
    }
}
