import Foundation
import IOKit.ps

extension Machine {
    public static func current() -> Machine {
        let info = ProcessInfo.processInfo
        return Machine(
            chip: systemText("machdep.cpu.brand_string"), macOS: info.operatingSystemVersionString,
            powerSource: currentPowerSource(), cores: info.processorCount, memoryGB: Int(info.physicalMemory >> 30),
            lowPowerMode: info.isLowPowerModeEnabled)
    }

    static func currentPowerSource() -> String {
        let source = IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue())
        return source.map { $0.takeUnretainedValue() as String } ?? "unknown"
    }

    private static func systemText(_ name: String) -> String {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: size)
        sysctlbyname(name, &bytes, &size, nil, 0)
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

extension Conditions {
    public static func now(_ moment: String) -> Conditions {
        var loads = [Double](repeating: 0, count: 3)
        getloadavg(&loads, 3)
        let thermal = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        return Conditions(
            moment: moment, loadAverage: loads[0], availableMemoryMB: availableMemoryMB(), thermalState: thermal,
            memoryPressure: MemoryPressure.current.rawValue, swapUsedMB: swapUsedMB(),
            powerSource: Machine.currentPowerSource())
    }

    private static func swapUsedMB() -> Int {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? Int(usage.xsu_used >> 20) : -1
    }

    private static func availableMemoryMB() -> Int {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let port = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, port) }
        let code = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(port, HOST_VM_INFO64, $0, &count)
            }
        }
        guard code == KERN_SUCCESS else { return -1 }
        let pages = UInt64(stats.free_count) + UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)
        return Int((pages * UInt64(getpagesize())) >> 20)
    }
}

extension MemoryPressure {
    /// The level macOS uses to decide when to ask apps to give memory back.
    public static var current: MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .unknown }
        return switch level {
        case 1: .normal
        case 2: .warning
        case 4: .critical
        default: .unknown
        }
    }
}
