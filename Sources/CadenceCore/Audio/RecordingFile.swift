import Foundation

/// The one audio format Cadence uses, which is also the only one the engine reads.
public enum AudioFormat {
    public static let sampleRate = 16_000

    public static func seconds(_ sampleCount: Int) -> Double {
        Double(sampleCount) / Double(sampleRate)
    }
}

/// A WAV file that grows on disk while the person speaks.
///
/// Every piece of audio is handed to the operating system as it arrives, so if
/// Cadence crashes only audio not yet delivered by the microphone is missing.
///
/// A WAV file states its length at the start, which is unknown until the end.
/// Until `finish()` the file claims to be empty; `repair` fixes a file that was
/// never finished by working out the length from the file's real size.
public final class RecordingFile {
    static let headerSize = 44

    public let url: URL
    public private(set) var sampleCount = 0
    private let handle: FileHandle

    public init(creating url: URL) throws {
        self.url = url
        handle = try PrivateFiles.create(url)
        try handle.write(contentsOf: Self.header(sampleCount: 0))
    }

    deinit { try? handle.close() }

    public func append(_ samples: [Int16]) throws {
        guard !samples.isEmpty else { return }
        do {
            // WAV stores the low byte first, as do all computers Cadence runs on.
            try handle.write(contentsOf: samples.withUnsafeBytes { Data($0) })
        } catch {
            // The disk may have filled up half-way through. Drop the partial
            // piece so the file still ends on a whole sample.
            try? handle.truncate(atOffset: UInt64(Self.headerSize + sampleCount * 2))
            throw error
        }
        sampleCount += samples.count
    }

    /// Writes a separate, complete WAV of everything recorded so far. Recording
    /// can carry on. Returns how many samples the copy holds.
    @discardableResult
    public func writeSnapshot(to destination: URL) throws -> Int {
        try? FileManager.default.removeItem(at: destination)
        // On a Mac this makes an instant copy that shares storage.
        try FileManager.default.copyItem(at: url, to: destination)
        let copy = try FileHandle(forUpdating: destination)
        defer { try? copy.close() }
        try copy.write(contentsOf: Self.header(sampleCount: sampleCount))
        return sampleCount
    }

    /// Writes a separate, complete WAV of the sound from one sample up to another.
    public func writeClip(_ range: Range<Int>, to destination: URL) throws {
        try? FileManager.default.removeItem(at: destination)
        let source = try FileHandle(forReadingFrom: url)
        defer { try? source.close() }
        try source.seek(toOffset: UInt64(Self.headerSize + range.lowerBound * 2))
        guard let sound = try source.read(upToCount: range.count * 2), sound.count == range.count * 2
        else { throw CocoaError(.fileReadCorruptFile) }
        let copy = try PrivateFiles.create(destination)
        defer { try? copy.close() }
        try copy.write(contentsOf: Self.header(sampleCount: range.count) + sound)
    }

    /// Reads back everything recorded so far.
    public func samples() throws -> [Int16] {
        let bytes = try Data(contentsOf: url).dropFirst(Self.headerSize).prefix(sampleCount * 2)
        guard bytes.count == sampleCount * 2 else { throw CocoaError(.fileReadCorruptFile) }
        return [Int16](unsafeUninitializedCapacity: sampleCount) { buffer, count in
            count = bytes.copyBytes(to: buffer) / 2
        }
    }

    /// Records the final length, making this a complete WAV file.
    public func finish() throws {
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: Self.header(sampleCount: sampleCount))
        try handle.seekToEnd()
    }

    /// Completes a file left behind by a crash. Safe to repeat, and harmless on
    /// a file that was finished properly. Returns the number of samples.
    @discardableResult
    public static func repair(_ url: URL) throws -> Int {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let size = Int(try handle.seekToEnd())
        // The crash may have cut the last sample in half.
        let sampleCount = max(0, size - headerSize) / 2
        try handle.truncate(atOffset: UInt64(headerSize + sampleCount * 2))
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: header(sampleCount: sampleCount))
        try PrivateFiles.flush(handle)
        return sampleCount
    }

    private static func header(sampleCount: Int) -> Data {
        // The format cannot describe more than 4 GB, about 37 hours of speech.
        let dataSize = UInt32(clamping: min(sampleCount * 2, Int(UInt32.max) - headerSize))
        let rate = UInt32(AudioFormat.sampleRate)
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        add("RIFF"); add(dataSize + UInt32(headerSize - 8)); add("WAVE")
        add("fmt "); add(UInt32(16))
        add(UInt16(1))  // uncompressed
        add(UInt16(1))  // one channel
        add(rate)
        add(rate * 2)  // bytes per second
        add(UInt16(2))  // bytes per sample
        add(UInt16(16))  // bits per sample
        add("data"); add(dataSize)
        return data
    }
}
