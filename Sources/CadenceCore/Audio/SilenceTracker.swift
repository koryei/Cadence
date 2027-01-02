import Foundation

/// Follows how loud the recording is, in slices of 20 ms.
///
/// It answers two different questions, with two different attitudes to doubt:
///
/// - "Has the person paused?" is a good guess. A wrong answer wastes a little work.
/// - "Has there been only silence since this point?" must never be wrongly
///   "yes", because the answer decides whether later audio is ignored. It says
///   yes only when every slice is about as quiet as the quietest moment heard.
///
/// Levels are in decibels relative to the loudest possible sound: 0 is the
/// maximum, normal speech is around -25 and a quiet room is around -60.
public struct SilenceTracker: Sendable {
    private static let sliceLength = AudioFormat.sampleRate / 50

    /// Speech is at least this much louder than the background.
    private static let speechMargin: Float = 9
    /// The background estimate drops at once but rises slowly (2 dB a second),
    /// so a long sentence is not mistaken for a noisy room.
    private static let backgroundRise: Float = 0.04
    private static let backgroundRange: ClosedRange<Float> = -70 ... -40

    /// Right after speech, a sound this much above the background still belongs to it.
    private static let softMargin: Float = 5
    private static let softSoundGap = sliceLength * 15
    /// Judged over 100 ms, because the noise of a room jumps up and down.
    private static let smoothedSlices = 5
    private static let sharpBackgroundRange: ClosedRange<Float> = -85 ... -40

    /// "Certain" silence stays this close to the quietest moment heard.
    private static let certainMargin: Float = 5
    /// Anything louder than this is never certain silence, even in a loud room.
    private static let loudestCertainSilence: Float = -45
    /// Quieter than this is inaudible: a few steps of a 16-bit sample.
    private static let inaudible: Float = -80

    /// A real pause is this much quieter than the average. The engine uses the same rule
    /// to split long recordings (`engine/patches/0009-cut-only-in-pauses.patch`).
    private static let pauseDrop: Float = 20
    private static let pauseSlices = 10

    public private(set) var sampleCount = 0
    /// Where the most recent speech ended, or nil if there has been none.
    public private(set) var lastSpeechEnd: Int?

    /// Where the soft sounds after the most recent speech ended, such as the "sh" of a
    /// whisper. They can only make speech last longer. They never count as speech on their
    /// own, or faint music in the room would be typed.
    private var lastSoftSoundEnd = 0

    /// How much of the sound so far was loud enough to be speech.
    public private(set) var speechSampleCount = 0

    /// How much real sound the microphone has delivered. While a microphone is still
    /// starting, it delivers nothing or perfect digital silence. A working one never does
    /// for long: even an empty room has some noise.
    public private(set) var liveSampleCount = 0

    /// One level for each complete slice: 200 bytes for a second of audio.
    private var levels: [Float] = []
    /// Slices whose levels were dropped by `forget`.
    private var forgottenSlices = 0
    private var current = Slice()
    private var background = backgroundRange.upperBound
    private var sharpBackground = sharpBackgroundRange.upperBound
    /// The latest sharpened levels, as powers.
    private var sharpPowers: [Double] = []
    private var quietest = Float.infinity
    /// The sum over all slices with sound in them, for the average loudness.
    private var totalPower = 0.0

    public init() {}

    public mutating func append(_ samples: [Int16]) {
        for sample in samples {
            current.add(sample)
            if current.count == Self.sliceLength { finishSlice() }
        }
        sampleCount += samples.count
    }

    /// True once there has been speech followed by at least this much quiet.
    public func hasPause(ofSamples length: Int) -> Bool {
        guard let lastSpeechEnd else { return false }
        return sampleCount - lastSpeechEnd >= length
    }

    /// Like `hasPause`, but soft sounds right after speech are not taken for a pause. Ask this
    /// where a wrong answer would split a quiet sentence for good.
    public func hasPauseWithoutSoftSounds(ofSamples length: Int) -> Bool {
        guard let lastSpeechEnd else { return false }
        return sampleCount - max(lastSpeechEnd, lastSoftSoundEnd) >= length
    }

    /// True only if everything from `sample` onwards is certainly silence.
    public func isOnlySilence(since sample: Int) -> Bool {
        guard sample < sampleCount else { return true }
        // What was forgotten can no longer be vouched for.
        guard sample >= forgottenSlices * Self.sliceLength else { return false }
        let limit = certainLimit
        // Start with the slice that contains the sample, and include the
        // unfinished slice at the end: a word may have just begun there.
        let firstSlice = max(0, sample) / Self.sliceLength - forgottenSlices
        return levels.dropFirst(firstSlice).allSatisfy { $0 <= limit } && current.level <= limit
    }

    /// True if the last 200 ms are so quiet that no word can reach into them. Only there
    /// may a recording be cut.
    public var endsInRealPause: Bool {
        let latest = levels.suffix(Self.pauseSlices)
        guard latest.count == Self.pauseSlices, liveSampleCount > 0 else { return false }
        let average = totalPower / Double(liveSampleCount / Self.sliceLength)
        let power = latest.reduce(0) { $0 + Self.power($1) } / Double(latest.count)
        return power <= average * Self.power(-Self.pauseDrop)
    }

    /// How much certain silence there is from `sample` on, before the first other sound.
    public func certainSilence(from sample: Int) -> Int {
        let first = sample / Self.sliceLength - forgottenSlices
        guard first >= 0 else { return 0 }
        let silent = levels.dropFirst(first).prefix { $0 <= certainLimit }.count
        return max(0, (forgottenSlices + first + silent) * Self.sliceLength - sample)
    }

    /// Anything louder may be a voice.
    private var certainLimit: Float {
        min(max(quietest + Self.certainMargin, Self.inaudible), Self.loudestCertainSilence)
    }

    private static func power(_ level: Float) -> Double { pow(10, Double(level) / 10) }

    /// Drops the levels before `sample`, so that a long session stays small.
    public mutating func forget(before sample: Int) {
        let count = min(sample / Self.sliceLength - forgottenSlices, levels.count)
        guard count > 0 else { return }
        levels.removeFirst(count)
        forgottenSlices += count
    }

    /// True if there is nothing to hear at all, as from a muted microphone.
    ///
    /// `isOnlySilence` compares with the quietest moment. If a voice is no louder
    /// than the hiss of the microphone, there is no such moment, and the voice
    /// itself is taken for silence. So this decides what may be thrown away.
    public var isInaudible: Bool {
        levels.allSatisfy { $0 <= Self.inaudible } && current.level <= Self.inaudible
    }

    /// The latest loudness from 0 to 1, for the waveform.
    public var inputLevel: Float {
        guard let latest = levels.last else { return 0 }
        return min(max((latest + 60) / 50, 0), 1)
    }

    private mutating func finishSlice() {
        let (level, sharpLevel) = (current.level, current.sharpLevel)
        current = Slice(after: current)
        levels.append(level)

        // Perfect digital silence is a microphone that is still starting or is
        // muted. It says nothing about how loud the room is.
        guard level > -.infinity else { return }
        liveSampleCount += Self.sliceLength
        quietest = min(quietest, level)
        totalPower += Self.power(level)
        background = min(level, background + Self.backgroundRise)
            .clamped(to: Self.backgroundRange)
        if level > background + Self.speechMargin {
            lastSpeechEnd = (forgottenSlices + levels.count) * Self.sliceLength
            speechSampleCount += Self.sliceLength
        }
        followSoftSounds(sharpLevel)
    }

    /// Uses a "sharpened" loudness, in which low sounds count for less. The hum of a room is
    /// mostly low and a whisper is mostly hiss, so this tells them apart where plain loudness
    /// cannot. `bench/accuracy-lab/README.md` has the figures.
    private mutating func followSoftSounds(_ level: Float) {
        sharpPowers = sharpPowers.suffix(Self.smoothedSlices - 1) + [Self.power(level)]
        let smoothed = Float(10 * log10(sharpPowers.reduce(0, +) / Double(sharpPowers.count)))
        sharpBackground = min(smoothed, sharpBackground + Self.backgroundRise)
            .clamped(to: Self.sharpBackgroundRange)
        guard let lastSpeechEnd else { return }
        let now = (forgottenSlices + levels.count) * Self.sliceLength
        // Both, because the average alone would make every loud word last 80 ms longer.
        if min(level, smoothed) > sharpBackground + Self.softMargin,
            now - max(lastSpeechEnd, lastSoftSoundEnd) <= Self.softSoundGap
        {
            lastSoftSoundEnd = now
        }
    }

    /// Running totals for one slice.
    private struct Slice: Sendable {
        var count = 0
        private var plain = Sums()
        private var sharp = Sums()
        private var last = 0

        init() {}
        init(after slice: Slice) { last = slice.last }

        mutating func add(_ sample: Int16) {
            let value = Int(sample)
            count += 1
            plain.add(value)
            // Taking away most of the sample before removes what changes slowly, which is
            // the low sounds. In tenths, to stay with whole numbers.
            sharp.add(10 * value - 9 * last)
            last = value
        }

        var level: Float { plain.level(count, loudest: 32_768) }
        var sharpLevel: Float { sharp.level(count, loudest: 327_680) }
    }

    private struct Sums: Sendable {
        private var sum = 0
        private var sumOfSquares = 0

        mutating func add(_ value: Int) {
            sum += value
            sumOfSquares += value * value
        }

        /// Loudness, ignoring any constant offset added by the microphone.
        func level(_ count: Int, loudest: Double) -> Float {
            guard count > 0 else { return -.infinity }
            let mean = Double(sum) / Double(count)
            let power = Double(sumOfSquares) / Double(count) - mean * mean
            guard power > 0 else { return -.infinity }
            return Float(10 * log10(power / (loudest * loudest)))
        }
    }
}

extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
