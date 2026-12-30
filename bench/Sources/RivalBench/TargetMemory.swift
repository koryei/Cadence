import BenchCore
import Darwin
import Foundation
import Synchronization

/// Reads the memory of the app under test, and of the helpers it starts, every
/// two milliseconds from the key press until the text is read.
///
/// It reads from outside the app, so the reading does not add to what is read.
/// A helper process is counted because an app that runs its engine in a second
/// process still costs the person that memory.
final class TargetMemorySampler: @unchecked Sendable {
    /// The moment the key went down, taken when this is made. Every reading is
    /// timed from it.
    private let startedAt: Moment = Clock.now
    private let state = Mutex<[RivalMemorySample]>([])
    private let isStopping = Mutex(false)
    private let finished = DispatchSemaphore(value: 0)

    init(pid: pid_t) {
        let thread = Thread { [self] in
            while !self.isStopping.withLock({ $0 }) {
                let now = Clock.now
                let processes = [pid] + Self.children(of: pid)
                var bytes = 0
                var seen = 0
                for process in processes {
                    guard let footprint = Self.footprint(of: process) else { continue }
                    bytes += footprint
                    seen += 1
                }
                if seen > 0 {
                    let atMs = Double(now - self.startedAt) / 1_000_000
                    self.state.withLock {
                        $0.append(RivalMemorySample(atMs: atMs, footprint: bytes, processes: seen))
                    }
                }
                usleep(2_000)
            }
            self.finished.signal()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Stops reading and returns what was seen. Safe to call more than once.
    func stop() -> RivalMemorySummary? {
        isStopping.withLock { $0 = true }
        finished.wait()
        finished.signal()
        return RivalMemorySummary(state.withLock { $0 })
    }

    private static func footprint(of pid: pid_t) -> Int? {
        var info = rusage_info_v4()
        let code = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        // A program that has just ended can still be listed, holding nothing.
        guard code == 0, info.ri_phys_footprint > 0 else { return nil }
        return Int(info.ri_phys_footprint)
    }

    private static func children(of pid: pid_t) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 64)
        _ = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.filter { $0 > 0 }
    }
}
