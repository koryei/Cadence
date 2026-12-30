import AVFoundation

/// Writes a clip to disk with `AVAudioFile`, the system class the app is
/// expected to use for microphone recordings. Everything except the last
/// tenth of a second is written while the key is "held"; the rest is written
/// after release, as with a real microphone buffer.
public final class ClipRecorder {
    private static let bufferSeconds = 0.1
    private var file: AVAudioFile?
    private let lastBuffer: AVAudioPCMBuffer

    public init(playing clip: URL, recordingTo destination: URL) throws {
        let source = try AVAudioFile(forReading: clip, commonFormat: .pcmFormatInt16, interleaved: true)
        let format = source.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let recording = try AVAudioFile(
            forWriting: destination, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let frames = AVAudioFrameCount(format.sampleRate * Self.bufferSeconds)

        func nextBuffer() throws -> AVAudioPCMBuffer {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
                throw BenchError("cannot create an audio buffer")
            }
            try source.read(into: buffer, frameCount: frames)
            return buffer
        }
        var pending = try nextBuffer()
        while source.framePosition < source.length {
            try recording.write(from: pending)
            pending = try nextBuffer()
        }
        file = recording
        lastBuffer = pending
    }

    /// Called at key release: writes the final buffer and closes the file.
    public func finish() throws {
        try file?.write(from: lastBuffer)
        file?.close()
        file = nil
    }
}
