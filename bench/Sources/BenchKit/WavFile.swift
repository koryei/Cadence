import BenchCore
import Foundation

public enum WavFile {
    /// The sound of a clip. The test clips are always 16 kHz, 16-bit and mono.
    public static func samples(of url: URL) throws -> [Int16] {
        let file = try Data(contentsOf: url)
        guard let marker = file.range(of: Data("data".utf8)) else {
            throw BenchError("\(url.lastPathComponent) is not a WAV file")
        }
        let sound = file.dropFirst(marker.upperBound + 4)
        return stride(from: sound.startIndex, to: sound.endIndex - 1, by: 2).map {
            Int16(bitPattern: UInt16(sound[$0]) | UInt16(sound[$0 + 1]) << 8)
        }
    }
}
