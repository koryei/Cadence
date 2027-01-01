import Foundation

/// Listens for a human voice in a recording.
///
/// A voice has a pitch: the same small wave comes back 75 to 360 times a second, for
/// longer than a click or a knock rings, and its pitch glides instead of jumping. Room
/// noise and most other sounds do not do that. Because it looks for the pattern and not for
/// loudness, it also hears a voice that is barely louder than the room.
///
/// A whisper has no pitch, so "no voice" never proves that nobody spoke. Use it only
/// where something else is suspicious already, and keep the recording.
enum VoiceCheck {
    /// The sound is thinned out to 4,000 samples a second. Pitch needs no more.
    private static let thinning = 4
    private static let rate = AudioFormat.sampleRate / thinning
    /// Each look compares 50 ms of sound with itself, a little later.
    private static let window = rate / 20
    private static let step = rate / 50
    /// The time between two waves of the highest and of the lowest voice.
    private static let shortest = rate / 360
    private static let longest = rate / 75
    /// How alike two neighbouring waves must be. 1 is identical. A word fades in and out,
    /// so its edges may be less alike, as long as its middle is clear.
    private static let likeness: Float = 0.5
    private static let clearLikeness: Float = 0.8
    /// So many looks in a row must agree: 50 ms, and 20 ms more for each further one. That
    /// makes 150 ms. Looks at the edges may hold only a part of the voice, so a very clear
    /// one can be half as long. Asking for more would leave out more coughs, but also half
    /// of all short words such as "oh". PLAN.md has the figures.
    private static let looksNeeded = 6

    /// Reads a finished WAV file of ours a piece at a time, since it may last for hours.
    static func hearsVoice(in recording: URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom: recording)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(RecordingFile.headerSize))
        var listener = Listener()
        while let bytes = try file.read(upToCount: 1 << 18), !bytes.isEmpty {
            let samples = [Int16](unsafeUninitializedCapacity: bytes.count / 2) { buffer, count in
                count = bytes.copyBytes(to: buffer) / 2
            }
            if listener.hearsVoice(in: samples) { return true }
        }
        return false
    }

    static func hearsVoice(in samples: [Int16]) -> Bool {
        var listener = Listener()
        return listener.hearsVoice(in: samples)
    }

    private struct Listener {
        private var sound: [Float] = []
        private var looks = 0
        private var lastLag = 0
        /// The clearest of those looks.
        private var clearest: Float = 0

        /// - Returns: true once a voice was heard.
        mutating func hearsVoice(in samples: [Int16]) -> Bool {
            for start in stride(from: 0, through: samples.count - thinning, by: thinning) {
                let sum = samples[start..<start + thinning].reduce(0) { $0 + Int($1) }
                sound.append(Float(sum) / Float(thinning))
            }
            var start = 0
            while start + window + longest <= sound.count {
                follow(pitch(at: start))
                if looks >= looksNeeded, clearest >= clearLikeness { return true }
                start += step
            }
            sound.removeFirst(start)
            return false
        }

        /// Counts looks in a row whose pitch is nearly the same.
        private mutating func follow(_ pitch: (lag: Int, likeness: Float)?) {
            guard let pitch else { return looks = 0 }
            let isSameVoice = looks > 0 && abs(pitch.lag - lastLag) <= max(2, lastLag / 8)
            looks = isSameVoice ? looks + 1 : 1
            clearest = isSameVoice ? max(clearest, pitch.likeness) : pitch.likeness
            lastLag = pitch.lag
        }

        /// The time after which the sound repeats itself best, or nil if it does not.
        private func pitch(at start: Int) -> (lag: Int, likeness: Float)? {
            let part = sound[start..<start + window + longest]
            let mean = part.reduce(0, +) / Float(part.count)
            let centred = part.map { $0 - mean }
            let lags = (shortest - 1)...longest
            let alike = lags.map { Self.likeness(centred, shiftedBy: $0) }
            var best: (lag: Int, likeness: Float)?
            // Only a true peak counts. A slow rumble is merely more alike the shorter the
            // shift, and has no peak.
            for index in alike.indices.dropFirst().dropLast()
            where alike[index] >= VoiceCheck.likeness && alike[index] >= alike[index - 1]
                && alike[index] >= alike[index + 1] && alike[index] > best?.likeness ?? 0
            {
                best = (lags.lowerBound + index, alike[index])
            }
            return best
        }

        private static func likeness(_ sound: [Float], shiftedBy lag: Int) -> Float {
            var (product, here, there): (Float, Float, Float) = (0, 0, 0)
            for index in 0..<window {
                let (a, b) = (sound[index], sound[index + lag])
                product += a * b
                here += a * a
                there += b * b
            }
            let size = (here * there).squareRoot()
            return size > 0 ? product / size : 0
        }
    }
}
