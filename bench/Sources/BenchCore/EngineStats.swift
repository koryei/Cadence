import Foundation

/// The engine's own figures, read from its `--stats` line.
public struct EngineStats: Codable, Equatable, Sendable {
    public let loadMs, melMs, encodeMs, decodeMs, totalMs: Double

    /// Reads "load 1.2 ms, mel 3.4 ms, encode ... total 9.9 ms, 1 lanes, ...".
    public init?(statsLine: String) {
        func value(_ name: String) -> Double? {
            guard let match = statsLine.range(of: "\(name) [0-9.]+ ms", options: .regularExpression) else { return nil }
            return Double(statsLine[match].dropFirst(name.count + 1).dropLast(3))
        }
        guard let load = value("load"), let mel = value("mel"), let encode = value("encode"),
              let decode = value("decode"), let total = value("total") else { return nil }
        (loadMs, melMs, encodeMs, decodeMs, totalMs) = (load, mel, encode, decode, total)
    }
}
