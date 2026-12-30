import Dispatch

/// A clock that only moves forward, so changes to the system time cannot
/// distort a measurement.
public struct Stopwatch: Sendable {
    private var lapStart = DispatchTime.now().uptimeNanoseconds
    private let start: UInt64

    public init() { start = lapStart }

    /// Milliseconds since the stopwatch was created.
    public func totalMs() -> Double { Self.milliseconds(from: start) }

    /// Milliseconds since the previous lap, and starts the next lap.
    public mutating func lapMs() -> Double {
        let now = DispatchTime.now().uptimeNanoseconds
        defer { lapStart = now }
        return Double(now - lapStart) / 1_000_000
    }

    private static func milliseconds(from start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}
