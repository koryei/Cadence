public enum MemoryPressure: String, Codable, Sendable {
    case normal, warning, critical, unknown
}

/// How much memory the pressure helper may take. Taking too much would make the
/// Mac unusable, so the limit depends on how much there is.
public enum PressureLimit {
    /// Half of the memory, and always leaving 6 GB for macOS and open apps: 8 GB
    /// on a 16 GB Mac, 2 GB on an 8 GB Mac.
    public static func mostGB(physicalGB: Int) -> Int {
        max(0, min(physicalGB / 2, physicalGB - 6))
    }

    public static func check(_ requestedGB: Int, physicalGB: Int) throws {
        let most = mostGB(physicalGB: physicalGB)
        guard requestedGB > 0, requestedGB <= most else {
            throw BenchError("the pressure helper may take 1 to \(most) GB on a Mac with \(physicalGB) GB")
        }
    }
}
