import AVFAudio
import CadenceCore

/// Converts a microphone's audio to the 16 kHz whole numbers the engine reads.
///
/// Used for one stretch of audio and then thrown away. The converter holds on to
/// a few milliseconds internally, which only `finish` brings out.
///
/// The benchmark in `bench/` times this, which is the only reason it is not
/// internal.
@_spi(Benchmark)
public final class SpeechConverter {
    enum Failure: Error { case unsupportedFormat, conversionFailed }

    private let input: AVAudioFormat
    private let output: AVAudioFormat
    private let converter: AVAudioConverter

    /// - Parameter sampleRate: of the incoming audio, which has one channel.
    public init(sampleRate: Double) throws {
        guard
            let input = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1,
                interleaved: false),
            let output = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: Double(AudioFormat.sampleRate),
                channels: 1, interleaved: true),
            let converter = AVAudioConverter(from: input, to: output)
        else { throw Failure.unsupportedFormat }
        converter.useBestResampling()
        self.input = input
        self.output = output
        self.converter = converter
    }

    public func convert(_ samples: [Float]) throws -> [Int16] {
        guard !samples.isEmpty else { return [] }
        let length = AVAudioFrameCount(samples.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: length),
            let channel = buffer.floatChannelData?[0]
        else { throw Failure.conversionFailed }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        buffer.frameLength = length
        return try run(on: buffer, afterwards: .noDataNow)
    }

    /// Returns what was still inside the converter.
    public func finish() throws -> [Int16] { try run(on: nil, afterwards: .endOfStream) }

    private func run(
        on buffer: AVAudioPCMBuffer?, afterwards: AVAudioConverterInputStatus
    ) throws -> [Int16] {
        let supply = Supply(buffer)
        var result: [Int16] = []
        while true {
            guard let piece = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 4_096) else {
                throw Failure.conversionFailed
            }
            var problem: NSError?
            let status = converter.convert(to: piece, error: &problem) { _, status in
                if let buffer = supply.take() {
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = afterwards
                return nil
            }
            if let samples = piece.int16ChannelData?[0] {
                result += UnsafeBufferPointer(start: samples, count: Int(piece.frameLength))
            }
            switch status {
            case .haveData where piece.frameLength > 0: continue
            case .haveData, .inputRanDry, .endOfStream: return result
            case .error: throw problem ?? Failure.conversionFailed
            @unknown default: throw Failure.conversionFailed
            }
        }
    }

    /// Hands out the buffer once. `@unchecked Sendable`: the converter asks for
    /// it during `convert`, on the same thread.
    private final class Supply: @unchecked Sendable {
        private var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer?) { self.buffer = buffer }
        func take() -> AVAudioPCMBuffer? {
            defer { buffer = nil }
            return buffer
        }
    }
}

extension AVAudioConverter {
    /// The finest sample-rate conversion macOS offers, so that the hiss of sounds such as
    /// "s", "f" and "th" survives the step from the microphone's rate down to 16 kHz.
    func useBestResampling() {
        sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        sampleRateConverterQuality = AVAudioQuality.max.rawValue
    }
}
