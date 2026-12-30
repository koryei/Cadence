import AVFoundation
import Testing
@testable import BenchCore

/// Losing the end of a recording would lose words and make the engine look
/// faster than it is, so the finished file must contain every sample.
@Test func finishedRecordingKeepsEverySampleInAPlainWAV() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "recorder-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    // 1.03 seconds, so the last buffer is only partly full.
    let samples = (0..<16_480).map { Int16(truncatingIfNeeded: $0 &* 37) }
    let source = folder.appending(path: "source.wav"), copy = folder.appending(path: "copy.wav")
    try wavFile(samples).write(to: source)

    let recorder = try ClipRecorder(playing: source, recordingTo: copy)
    #expect(try AVAudioFile(forReading: copy).length < 16_480, "the end must be written after release")
    try recorder.finish()

    let contents = try Data(contentsOf: copy)
    let dataTag = try #require(contents.range(of: Data("data".utf8)))
    #expect(contents[(dataTag.upperBound + 4)...] == wavFile(samples)[44...])
    // Format 1 is plain PCM, the only kind the engine accepts.
    let formatTag = try #require(contents.range(of: Data("fmt ".utf8)))
    #expect(contents[formatTag.upperBound + 4] == 1 && contents[formatTag.upperBound + 5] == 0)
}

private func wavFile(_ samples: [Int16]) -> Data {
    func bytes<Number: FixedWidthInteger>(_ value: Number) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    let size = UInt32(samples.count * 2)
    var file = Data("RIFF".utf8) + bytes(size + 36) + Data("WAVEfmt ".utf8) + bytes(UInt32(16))
    file += bytes(UInt16(1)) + bytes(UInt16(1)) + bytes(UInt32(16_000)) + bytes(UInt32(32_000))
    file += bytes(UInt16(2)) + bytes(UInt16(16)) + Data("data".utf8) + bytes(size)
    return samples.reduce(into: file) { $0 += bytes($1) }
}
