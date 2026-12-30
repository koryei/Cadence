#if !os(macOS)
    import Foundation

    // Lets the tools be tried on Linux. Nothing measured there says anything
    // about a Mac, so these only fill in what is needed to run.

    extension Machine {
        public static func current() -> Machine {
            let info = ProcessInfo.processInfo
            return Machine(
                chip: "not a Mac", macOS: info.operatingSystemVersionString, powerSource: "unknown",
                cores: info.processorCount, memoryGB: Int(info.physicalMemory >> 30), lowPowerMode: false)
        }
    }

    extension Conditions {
        public static func now(_ moment: String) -> Conditions {
            Conditions(
                moment: moment, loadAverage: 0, availableMemoryMB: -1, thermalState: "unknown",
                memoryPressure: MemoryPressure.current.rawValue, swapUsedMB: -1, powerSource: "unknown")
        }
    }

    extension MemoryPressure {
        public static var current: MemoryPressure { .unknown }
    }
#endif
