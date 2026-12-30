import BenchCore
@_spi(Benchmark) import CadenceMac
import Foundation

/// Times what happens to the sound between the audio thread and the session:
/// `SampleRing` and `SpeechConverter`, used the way `Microphone` uses them. The
/// sound is made up, so no microphone and no permission are involved.
func measureResampling() throws -> [ResamplingTimes] {
    let rate = 48_000
    let repeats = 20
    return try [1.5, 5, 15, 20].map { seconds in
        let sound = madeUpSound(count: Int(seconds * Double(rate)))
        var pieces: [Double] = [], drains: [Double] = [], totals: [Double] = []
        for _ in 1...repeats {
            let ring = SampleRing(capacity: rate * 4)
            let converter = try SpeechConverter(sampleRate: Double(rate))
            var converted = 0, total = 0.0
            // The audio thread writes 512 samples at a time, and every 30 ms the
            // microphone code empties the ring. The end is left for the drain.
            var written = 0, nextRead = rate * 30 / 1000
            while written < sound.count {
                let start = written, count = min(512, sound.count - start)
                ring.write(count) { sound[start + $0] }
                written += count
                guard written >= nextRead, written < sound.count else { continue }
                nextRead += rate * 30 / 1000
                let watch = Stopwatch()
                converted += try converter.convert(ring.takeAll()).count
                let time = watch.totalMs()
                pieces.append(time)
                total += time
            }
            let watch = Stopwatch()
            converted += try converter.convert(ring.takeAll()).count
            converted += try converter.finish().count
            drains.append(watch.totalMs())
            totals.append(total)
            // Fast but wrong would be no result: nothing may be missing.
            guard abs(converted - Int(seconds * 16_000)) <= 16, ring.lostSamples == 0 else {
                throw BenchError("resampling \(seconds) s gave \(converted) samples")
            }
        }
        return ResamplingTimes(
            seconds: seconds, pieceMedianMs: Statistics.median(of: pieces) ?? 0, pieceMaxMs: pieces.max() ?? 0,
            totalMs: Statistics.median(of: totals) ?? 0, drainMedianMs: Statistics.median(of: drains) ?? 0,
            drainMaxMs: drains.max() ?? 0, repeats: repeats)
    }
}

/// A few tones with a slow rise and fall, a little like a voice.
private func madeUpSound(count: Int) -> [Float] {
    (0..<count).map { index in
        let time = Float(index) / 48_000
        let loudness = 0.2 + 0.1 * sin(2 * .pi * 3 * time)
        return loudness * (sin(2 * .pi * 140 * time) + 0.5 * sin(2 * .pi * 720 * time) + 0.2 * sin(2 * .pi * 2_900 * time))
    }
}
