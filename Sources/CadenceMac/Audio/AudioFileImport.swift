import AVFAudio
import CadenceCore

/// Turns an audio file someone dropped on Cadence into the WAV the engine reads.
///
/// The file is read a piece at a time, so a long recording never has to fit in
/// memory.
public enum AudioFileImport {
    public static let fileExtensions: Set<String> = ["m4a", "mp3", "wav"]

    /// Longer files are refused. The engine holds the whole sound spectrum in
    /// memory, about 115 MB for each hour, so there has to be an end somewhere.
    public static let longestHours = 4

    public enum Failure: Error { case unreadable, tooLong }

    public static func accepts(_ url: URL) -> Bool {
        url.isFileURL && fileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Returns false if the file ended before the length it claims, so words may
    /// be missing. Stops if the surrounding task is cancelled.
    public static func convert(_ source: URL, to destination: URL) throws -> Bool {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: source) } catch { throw Failure.unreadable }

        let input = file.processingFormat
        let longest = longestHours * 3_600
        guard file.length > 0, input.sampleRate > 0 else { throw Failure.unreadable }
        guard Double(file.length) / input.sampleRate <= Double(longest) else {
            throw Failure.tooLong
        }
        guard
            let output = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: Double(AudioFormat.sampleRate),
                channels: 1, interleaved: true),
            let converter = AVAudioConverter(from: input, to: output),
            let read = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 32_768),
            let piece = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 16_384)
        else { throw Failure.unreadable }
        // Without this, only the first channel of a stereo file would be heard.
        converter.downmix = input.channelCount > 1
        converter.useBestResampling()

        let wav = try RecordingFile(creating: destination)
        let reader = Reader(file, into: read)
        while true {
            try Task.checkCancellation()
            var problem: NSError?
            let status = converter.convert(to: piece, error: &problem) { _, status in
                guard let buffer = reader.next() else {
                    status.pointee = .endOfStream
                    return nil
                }
                status.pointee = .haveData
                return buffer
            }
            // A damaged stretch is an error, never a silent gap in the text.
            guard !reader.failed, status != .error else { throw Failure.unreadable }
            if let samples = piece.int16ChannelData?[0] {
                try wav.append(
                    Array(UnsafeBufferPointer(start: samples, count: Int(piece.frameLength))))
            }
            // The stated length of a file is not always true.
            guard wav.sampleCount <= longest * AudioFormat.sampleRate else { throw Failure.tooLong }
            if status == .endOfStream || piece.frameLength == 0 { break }
        }
        try wav.finish()
        guard wav.sampleCount > 0 else { throw Failure.unreadable }
        // A second of slack, because compressed files only estimate their length.
        return Double(file.length - file.framePosition) <= input.sampleRate
    }

    /// Feeds the converter. `@unchecked Sendable`: the converter asks for more
    /// during `convert`, on the same thread.
    private final class Reader: @unchecked Sendable {
        private let file: AVAudioFile
        private let buffer: AVAudioPCMBuffer
        private(set) var failed = false

        init(_ file: AVAudioFile, into buffer: AVAudioPCMBuffer) {
            self.file = file
            self.buffer = buffer
        }

        /// Nil at the end of the file, or after a read that failed.
        func next() -> AVAudioPCMBuffer? {
            guard !failed, file.framePosition < file.length else { return nil }
            do { try file.read(into: buffer) } catch {
                failed = true
                return nil
            }
            return buffer.frameLength > 0 ? buffer : nil
        }
    }
}
