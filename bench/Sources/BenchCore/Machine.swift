import Foundation
import IOKit.ps

/// What computer produced a result. Deliberately leaves out names, serial
/// numbers and folder paths, because results are published.
public struct Machine: Codable, Sendable {
    public let chip, macOS, powerSource: String
    public let cores: Int
    public let memoryGB: Int
    public let lowPowerMode: Bool

    public static func current() -> Machine {
        let info = ProcessInfo.processInfo
        let source = IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue())
        return Machine(
            chip: systemText("machdep.cpu.brand_string"),
            macOS: info.operatingSystemVersionString,
            powerSource: source.map { $0.takeUnretainedValue() as String } ?? "unknown",
            cores: info.processorCount, memoryGB: Int(info.physicalMemory >> 30),
            lowPowerMode: info.isLowPowerModeEnabled)
    }

    private static func systemText(_ name: String) -> String {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: size)
        sysctlbyname(name, &bytes, &size, nil, 0)
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// How busy the computer was at one moment, which helps explain slow runs.
public struct Conditions: Codable, Sendable {
    public let moment: String
    /// Average number of programs wanting a processor over the last minute.
    public let loadAverage: Double
    /// Memory that is empty, or holds file copies that can be thrown away.
    public let availableMemoryMB: Int
    public let thermalState: String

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
            moment: moment, loadAverage: loads[0], availableMemoryMB: availableMemoryMB(), thermalState: thermal)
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
