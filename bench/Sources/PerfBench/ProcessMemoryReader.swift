import BenchCore
import Foundation

#if os(macOS)
    import Darwin

    enum ProcessMemoryReader {
        /// Nil once the program is gone.
        static func read(_ pid: Int32) -> ProcessMemory? {
            var info = rusage_info_v4()
            let code = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            // A program that has just ended can still be listed, holding nothing.
            guard code == 0, info.ri_resident_size > 0 else { return nil }
            return ProcessMemory(
                footprint: Int(info.ri_phys_footprint), resident: Int(info.ri_resident_size),
                lifetimeMaxFootprint: Int(info.ri_lifetime_max_phys_footprint))
        }

        static func children(of pid: Int32) -> [Int32] {
            var pids = [Int32](repeating: 0, count: 64)
            _ = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<Int32>.size))
            return pids.filter { $0 > 0 }
        }
    }
#else
    /// Linux has no footprint. Its resident size stands in, so that the tool can
    /// be tried there. Such figures say nothing about a Mac.
    enum ProcessMemoryReader {
        static func read(_ pid: Int32) -> ProcessMemory? {
            guard let text = try? String(contentsOfFile: "/proc/\(pid)/statm", encoding: .utf8),
                let pages = text.split(separator: " ").dropFirst().first.flatMap({ Int($0) }), pages > 0
            else { return nil }
            let bytes = pages * 4096
            return ProcessMemory(footprint: bytes, resident: bytes, lifetimeMaxFootprint: bytes)
        }

        static func children(of pid: Int32) -> [Int32] {
            let threads = (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/task")) ?? []
            return threads.flatMap { thread in
                let list = try? String(contentsOfFile: "/proc/\(pid)/task/\(thread)/children", encoding: .utf8)
                return (list ?? "").split(separator: " ").compactMap { Int32($0) }
            }
        }
    }
#endif
