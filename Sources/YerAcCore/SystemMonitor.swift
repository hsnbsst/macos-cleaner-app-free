import Foundation
import Darwin
import IOKit.ps

public struct CPULoad: Codable {
    public let user: Double, system: Double, idle: Double
    public var used: Double { user + system }
    public static func between(_ previous: [UInt32], _ current: [UInt32]) -> CPULoad? {
        guard previous.count == 4, current.count == 4 else { return nil }
        let delta = zip(previous, current).map { Double($1 &- $0) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return CPULoad(user: (delta[0] + delta[3]) / total, system: delta[1] / total, idle: delta[2] / total)
    }
}
public struct MemoryReading: Codable {
    public let total: Int64, used: Int64, wired: Int64, compressed: Int64, swap: Int64?
    public let pressure: Int?
    public var available: Int64 { max(0, total - used) }
}
public struct BatteryReading: Codable {
    public let percent: Int, charging: Bool, externalPower: Bool, minutes: Int?
    public let health: String?, temperatureCelsius: Int?
}
public struct NetworkReading: Codable {
    public let download: Double, upload: Double
    public let interfaces: [String]
    public static func rates(previous: [String: [UInt64]], current: [String: [UInt64]], elapsed: Double) -> NetworkReading? {
        guard elapsed > 0, elapsed < 30 else { return nil }
        var down: Double = 0, up: Double = 0
        let common = Set(previous.keys).intersection(current.keys).sorted()
        for name in common {
            guard let p = previous[name], let c = current[name], p.count == 2, c.count == 2 else { continue }
            // Interface resets and newly connected devices must not produce spikes.
            if c[0] >= p[0] { down += Double(c[0] - p[0]) / elapsed }
            if c[1] >= p[1] { up += Double(c[1] - p[1]) / elapsed }
        }
        return NetworkReading(download: down, upload: up, interfaces: current.keys.sorted())
    }
}
public struct ProcessReading: Identifiable, Codable {
    public let id: Int32, name: String, memory: Int64
    public static func parse(_ output: String) -> [ProcessReading] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard fields.count == 3, let pid = Int32(fields[0]), pid > 0, let rss = Int64(fields[1]), rss >= 0, rss <= Int64.max / 1024 else { return nil }
            return ProcessReading(id: pid, name: URL(fileURLWithPath: String(fields[2])).lastPathComponent, memory: rss * 1024)
        }.sorted { $0.memory > $1.memory }
    }
}
public struct SystemReading: Codable {
    public var hardware: HardwareReading?
    public var cpu: CPULoad?
    public var memory: MemoryReading?
    public var battery: BatteryReading?
    public var network: NetworkReading?
    public var processes: [ProcessReading] = []
    public var uptime: Double = 0
    public var thermal: Int = 0
    public var sampledAt: Date = Date()
    public init() {}
}

/// Sampling state is protected by a lock. No UI, interception, or privileged APIs.
public final class SystemMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let hardwareMonitor=HardwareMonitor()
    private var previousCPU: [UInt32]?
    private var previousNetwork: [String: [UInt64]]?
    private var previousTime: Double?
    public init() {}
    public func sample(includeProcesses: Bool = true, includeHardware:Bool = true) -> SystemReading {
        lock.lock(); defer { lock.unlock() }
        var reading = SystemReading()
        if let previousTime, ProcessInfo.processInfo.systemUptime - previousTime > 15 { previousCPU = nil; previousNetwork = nil }
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &cpu) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if status == KERN_SUCCESS {
            let ticks = [cpu.cpu_ticks.0, cpu.cpu_ticks.1, cpu.cpu_ticks.2, cpu.cpu_ticks.3]
            if let previousCPU { reading.cpu = CPULoad.between(previousCPU, ticks) }
            previousCPU = ticks
        }
        if includeHardware{reading.hardware=hardwareMonitor.sample()}
        reading.memory = memory(host)
        reading.battery = battery()
        let network = networkCounters(), now = ProcessInfo.processInfo.systemUptime
        if let previousNetwork, let previousTime { reading.network = NetworkReading.rates(previous: previousNetwork, current: network, elapsed: now - previousTime) }
        previousNetwork = network; previousTime = now
        reading.uptime = now
        reading.thermal = ProcessInfo.processInfo.thermalState.rawValue
        if includeProcesses { reading.processes = Array(ProcessReading.parse(Command.run("/bin/ps", ["-axo", "pid=,rss=,comm="], timeout: 3).text).prefix(6)) }
        return reading
    }
    private func memory(_ host: host_t) -> MemoryReading? {
        var vm = vm_statistics64_data_t(), page: vm_size_t = 0
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard status == KERN_SUCCESS, host_page_size(host, &page) == KERN_SUCCESS else { return nil }
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        // File-backed and purgeable pages can be reclaimed by macOS.
        let usedPages = max(0, Int64(vm.active_count) + Int64(vm.inactive_count) + Int64(vm.wire_count) + Int64(vm.compressor_page_count) - Int64(vm.external_page_count) - Int64(vm.purgeable_count))
        var pressure: Int32 = 0, pressureSize = MemoryLayout<Int32>.size
        let pressureOK = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &pressureSize, nil, 0) == 0
        var swap = xsw_usage(), swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        return MemoryReading(total: total, used: min(total, usedPages * Int64(page)), wired: Int64(vm.wire_count) * Int64(page), compressed: Int64(vm.compressor_page_count) * Int64(page), swap: swapOK ? Int64(swap.xsu_used) : nil, pressure: pressureOK ? Int(pressure) : nil)
    }
    private func battery() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            let temperature = d[kIOPSTemperatureKey] as? Int
            return BatteryReading(percent: Swift.max(0, Swift.min(100, Int(Double(current) / Double(max) * 100))), charging: charging,
                                  externalPower: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, minutes: minutes.flatMap { $0 > 0 ? $0 : nil },
                                  health: d[kIOPSBatteryHealthKey] as? String, temperatureCelsius: temperature.flatMap { (-30...100).contains($0) ? $0 : nil })
        }
        return nil
    }
    private func networkCounters() -> [String: [UInt64]] {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return [:] }
        defer { freeifaddrs(first) }
        var output: [String: [UInt64]] = [:], cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let a = entry.pointee, name = String(cString: a.ifa_name)
            guard name.hasPrefix("en"), a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  a.ifa_flags & UInt32(IFF_UP) != 0, a.ifa_flags & UInt32(IFF_RUNNING) != 0, let data = a.ifa_data else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            output[name] = [UInt64(stats.ifi_ibytes), UInt64(stats.ifi_obytes)]
        }
        return output
    }
}
