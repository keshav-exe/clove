import Darwin
import Foundation
import IOKit
import IOKit.ps

struct CareHealthSnapshot: Sendable {
    /// Three minutes of readings, two seconds apart.
    static let historyCapacity = 90

    var at = Date.now
    var cpuUsage: Double = 0
    /// Percent, per core.
    var cores: [Double] = []
    var cpuCores = 0
    var load: (Double, Double, Double) = (0, 0, 0)
    var memoryUsed: Int64 = 0
    /// The parts of what's used, as Activity Monitor splits it.
    var memoryApps: Int64 = 0
    var memoryWired: Int64 = 0
    var memoryCompressed: Int64 = 0
    var memoryTotal: Int64 = 0
    var memoryPressure: Pressure = .normal
    var swapUsed: Int64 = 0
    var diskUsed: Int64 = 0
    var diskTotal: Int64 = 0
    var diskFree: Int64 = 0
    /// MB/s.
    var diskRead: Double = 0
    var diskWrite: Double = 0
    /// Bytes per second.
    var networkIn: Double = 0
    var networkOut: Double = 0
    var battery: Battery?
    var thermal: ProcessInfo.ThermalState = .nominal
    var uptime: TimeInterval = 0
    var hardware = Hardware()

    var memoryPercent: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) * 100 : 0 }
    var diskPercent: Double { diskTotal > 0 ? Double(diskUsed) / Double(diskTotal) * 100 : 0 }

    var isDiskAlmostFull: Bool { diskPercent >= 90 && diskFree < 30_000_000_000 }

    enum Pressure: String, Sendable { case normal, warn, critical }

    struct Battery: Sendable {
        var percent: Int
        var isCharging: Bool
        var cycles: Int
        /// Full-charge capacity as a share of design capacity, 0 if unknown.
        var health: Int
    }

    struct Hardware: Sendable {
        var model = ""
        var chip = ""
        var memory: Int64 = 0
        var os = ""
    }
}

/// The health score: 100 minus penalties for CPU, memory, pressure, disk,
/// thermal, disk I/O, battery wear and uptime.
struct CareHealthScore: Sendable {
    let score: Int
    let label: String
    let issues: [String]

    /// Percent, past which a reading is called out.
    static let highCPU = 85.0
    static let highMemory = 88.0

    static func calculate(_ s: CareHealthSnapshot, cpuTemperature: Double = 0) -> CareHealthScore {
        var score = 100.0
        var issues: [String] = []

        // CPU: 30 points, from 50 % to 100 %.
        if s.cpuUsage > 50 {
            score -= s.cpuUsage > 85 ? 30 * (s.cpuUsage - 50) / 50 : 15 * (s.cpuUsage - 50) / 35
            if s.cpuUsage > highCPU { issues.append("High CPU") }
        }
        // Memory: 25 points, from 70 % to 100 %.
        let memory = s.memoryPercent
        if memory > 70 {
            score -= memory > 88 ? 25 * (memory - 70) / 30 : 12.5 * (memory - 70) / 18
            if memory > highMemory { issues.append("High memory") }
        }
        switch s.memoryPressure {
        case .warn: score -= 5; issues.append("Memory pressure")
        case .critical: score -= 15; issues.append("Critical memory")
        case .normal: break
        }
        // Disk: 20 points, from 80 % to 100 %. Critical is 90 % with under 30 GB free.
        let disk = s.diskPercent
        if disk > 80 {
            score -= disk > 93 ? 20 * (disk - 80) / 20 : 10 * (disk - 80) / 13
        }
        if s.isDiskAlmostFull { issues.append("Disk almost full") }
        // Thermal: 15 points, from 65 °C to 85 °C, when a temperature is known.
        if cpuTemperature > 65 {
            if cpuTemperature > 85 { score -= 15; issues.append("Overheating") } else { score -= 15 * (cpuTemperature - 65) / 20 }
        } else if s.thermal == .serious || s.thermal == .critical {
            score -= 15
            issues.append("Overheating")
        }
        // Disk I/O: 10 points, from 50 to 150 MB/s.
        let io = s.diskRead + s.diskWrite
        if io > 50 {
            if io > 150 { score -= 10; issues.append("Heavy disk activity") } else { score -= 10 * (io - 50) / 100 }
        }
        // Battery wear.
        if let battery = s.battery {
            switch batteryHealth(cycles: battery.cycles, capacity: battery.health).severity {
            case .danger: score -= 5; issues.append("Battery service soon")
            case .warn: score -= 2
            default: break
            }
        }
        // Uptime.
        if s.uptime > 14 * 86_400 {
            score -= 3
            issues.append("Restart recommended")
        } else if s.uptime > 7 * 86_400 {
            score -= 1
        }

        let clamped = Int(min(100, max(0, score)))
        let label = switch clamped {
        case 85...: "Excellent"
        case 65...: "Good"
        case 45...: "Fair"
        default: "Needs attention"
        }
        return CareHealthScore(score: clamped, label: label, issues: issues)
    }

    enum Severity { case ok, warn, danger, unknown }

    /// `batteryHealthLabel`: Apple rates current batteries for 1000 cycles at 80 %.
    static func batteryHealth(cycles: Int, capacity: Int) -> (label: String, severity: Severity) {
        if capacity > 0, capacity < 60 { return ("Service soon", .danger) }
        if cycles > 1000 || (capacity > 0 && capacity < 80) { return ("Fair", .warn) }
        if capacity <= 0 { return ("", .unknown) }
        return ("Healthy", .ok)
    }
}

/// Samples the machine. Rates (CPU, disk, network) come from the change since
/// the previous sample, so keep one sampler and call it every couple of seconds.
/// A quick read for the notch.
struct CareVitals: Sendable, Equatable {
    var cpu: Double
    var memory: Double
    var pressure: CareHealthSnapshot.Pressure
}

final class CareHealthSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var lastCPU: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)] = []
    private var lastDisk: (read: UInt64, write: UInt64, at: Date)?
    private var lastNetwork: (received: UInt64, sent: UInt64, at: Date)?
    /// Asking for purgeable space is slow and it barely moves: once every half minute.
    private var volume: (reading: StorageVolume?, at: Date)?
    private lazy var hardware = Self.readHardware()

    func sample() -> CareHealthSnapshot {
        lock.lock()
        defer { lock.unlock() }
        var s = CareHealthSnapshot()
        s.hardware = hardware
        (s.cpuUsage, s.cores) = cpuUsage()
        s.cpuCores = ProcessInfo.processInfo.activeProcessorCount
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { s.load = (loads[0], loads[1], loads[2]) }
        let memory = Self.memory()
        s.memoryTotal = memory.total
        s.memoryApps = memory.apps
        s.memoryWired = memory.wired
        s.memoryCompressed = memory.compressed
        s.memoryUsed = memory.used
        s.memoryPressure = Self.pressure()
        s.swapUsed = Self.swap()
        if volume.map({ s.at.timeIntervalSince($0.at) > 30 }) ?? true { volume = (StorageVolume.current(), s.at) }
        if let volume = volume?.reading {
            s.diskTotal = volume.capacity
            s.diskFree = volume.available
            s.diskUsed = volume.used
        }
        (s.diskRead, s.diskWrite) = diskRates()
        (s.networkIn, s.networkOut) = networkRates()
        s.battery = Self.battery()
        s.thermal = ProcessInfo.processInfo.thermalState
        s.uptime = Self.uptime()
        return s
    }

    /// Only the readings used by the notch. Avoid a volume query on each tick.
    func glance() -> CareVitals {
        lock.lock()
        defer { lock.unlock() }
        let memory = Self.memory()
        return CareVitals(
            cpu: cpuUsage().total,
            memory: memory.total > 0 ? Double(memory.used) / Double(memory.total) * 100 : 0,
            pressure: Self.pressure()
        )
    }

    // MARK: - CPU

    private func cpuUsage() -> (total: Double, cores: [Double]) {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return (0, []) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var current: [(UInt64, UInt64, UInt64, UInt64)] = []
        for core in 0..<Int(count) {
            let base = core * Int(CPU_STATE_MAX)
            current.append((
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ))
        }
        defer { lastCPU = current.map { (user: $0.0, system: $0.1, idle: $0.2, nice: $0.3) } }
        guard lastCPU.count == current.count else { return (0, []) }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        var cores: [Double] = []
        for (now, before) in zip(current, lastCPU) {
            let user = now.0 &- before.user, system = now.1 &- before.system, idle = now.2 &- before.idle, nice = now.3 &- before.nice
            let worked = user + system + nice
            busy += worked
            total += worked + idle
            cores.append(worked + idle > 0 ? Double(worked) / Double(worked + idle) * 100 : 0)
        }
        return (total > 0 ? Double(busy) / Double(total) * 100 : 0, cores)
    }

    // MARK: - Memory

    private static func memory() -> (used: Int64, total: Int64, apps: Int64, wired: Int64, compressed: Int64) {
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return (0, total, 0, 0, 0) }
        let page = Int64(sysconf(_SC_PAGESIZE))
        // Activity Monitor's "Memory Used": app memory + wired + compressed.
        let apps = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count)) * page
        let wired = Int64(stats.wire_count) * page
        let compressed = Int64(stats.compressor_page_count) * page
        return (apps + wired + compressed, total, apps, wired, compressed)
    }

    private static func pressure() -> CareHealthSnapshot.Pressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        switch level {
        case 4: return .critical
        case 2: return .warn
        default: return .normal
        }
    }

    private static func swap() -> Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_used)
    }

    // MARK: - Disk I/O

    private func diskRates() -> (Double, Double) {
        var read: UInt64 = 0
        var write: UInt64 = 0
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return (0, 0) }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let property = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                read += (property["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write += (property["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        let now = Date.now
        defer { lastDisk = (read, write, now) }
        guard let last = lastDisk else { return (0, 0) }
        let seconds = now.timeIntervalSince(last.at)
        guard seconds > 0 else { return (0, 0) }
        return (Double(read &- last.read) / seconds / 1_000_000, Double(write &- last.write) / seconds / 1_000_000)
    }

    // MARK: - Network

    private func networkRates() -> (Double, Double) {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            if entry.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), !name.hasPrefix("lo"), let data = entry.pointee.ifa_data {
                let stats = data.assumingMemoryBound(to: if_data.self).pointee
                received += UInt64(stats.ifi_ibytes)
                sent += UInt64(stats.ifi_obytes)
            }
            cursor = entry.pointee.ifa_next
        }
        let now = Date.now
        defer { lastNetwork = (received, sent, now) }
        guard let last = lastNetwork else { return (0, 0) }
        let seconds = now.timeIntervalSince(last.at)
        guard seconds > 0, received >= last.received, sent >= last.sent else { return (0, 0) }
        return (Double(received - last.received) / seconds, Double(sent - last.sent) / seconds)
    }

    // MARK: - Battery

    private static func battery() -> CareHealthSnapshot.Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = description[kIOPSMaxCapacityKey] as? Int ?? 100
            var battery = CareHealthSnapshot.Battery(
                percent: max > 0 ? current * 100 / max : current,
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                cycles: 0,
                health: 0
            )
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if service != 0 {
                defer { IOObjectRelease(service) }
                func number(_ key: String) -> Int {
                    (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue ?? 0
                }
                battery.cycles = number("CycleCount")
                let design = number("DesignCapacity")
                let full = number("AppleRawMaxCapacity") > 0 ? number("AppleRawMaxCapacity") : number("NominalChargeCapacity")
                if design > 0, full > 0 { battery.health = min(100, full * 100 / design) }
            }
            return battery
        }
        return nil
    }

    // MARK: - System

    private static func uptime() -> TimeInterval {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &boot, &size, nil, 0) == 0 else { return 0 }
        return Date.now.timeIntervalSince1970 - TimeInterval(boot.tv_sec)
    }

    private static func readHardware() -> CareHealthSnapshot.Hardware {
        func string(_ name: String) -> String {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
            return CareApps.string(buffer)
        }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return .init(
            model: string("hw.model"),
            chip: string("machdep.cpu.brand_string"),
            memory: Int64(ProcessInfo.processInfo.physicalMemory),
            os: "macOS \(version.majorVersion).\(version.minorVersion)\(version.patchVersion > 0 ? ".\(version.patchVersion)" : "")"
        )
    }
}
