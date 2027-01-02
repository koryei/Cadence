import Foundation
import Testing

@testable import CadenceCore

struct RecordingFileTests {
    let folder: TemporaryFolder
    let url: URL

    init() throws {
        folder = try TemporaryFolder()
        url = folder.url.appendingPathComponent("a.wav")
    }

    @Test func recordingCutOffByACrashIsRecoveredWithEverySample() throws {
        let samples = speech(0.5)
        let file = try RecordingFile(creating: url)
        try file.append(samples)
        // The crash: no finish(), and half a sample written at the end.
        let raw = try FileHandle(forWritingTo: url)
        try raw.seekToEnd()
        try raw.write(contentsOf: Data([7]))
        try raw.close()

        #expect(try RecordingFile.repair(url) == samples.count)
        #expect(try statedSampleCount(url) == samples.count)
        let audio = try Data(contentsOf: url).dropFirst(44)
        #expect(Data(audio) == samples.withUnsafeBytes { Data($0) })
    }

    @Test func snapshotIsCompleteAndRecordingCarriesOn() throws {
        let copy = folder.url.appendingPathComponent("a.draft")
        let file = try RecordingFile(creating: url)
        try file.append(speech(0.5))
        #expect(try file.writeSnapshot(to: copy) == 8_000)
        try file.append(speech(0.25))
        try file.finish()

        #expect(try statedSampleCount(copy) == 8_000)
        #expect(try statedSampleCount(url) == 12_000)
        #expect(try permissions(copy) == 0o600)
    }

    /// Every field an independent WAV reader checks, byte for byte.
    @Test func headerIsSixteenKilohertzMonoSixteenBit() throws {
        let file = try RecordingFile(creating: url)
        try file.append([1, -2])
        try file.finish()
        let expected: [UInt8] =
            Array("RIFF".utf8) + [40, 0, 0, 0] + Array("WAVEfmt ".utf8) + [16, 0, 0, 0, 1, 0, 1, 0]
            + [0x80, 0x3E, 0, 0, 0, 0x7D, 0, 0, 2, 0, 16, 0] + Array("data".utf8) + [4, 0, 0, 0]
            + [1, 0, 0xFE, 0xFF]
        #expect(try Array(Data(contentsOf: url)) == expected)
    }
}

struct SilenceTrackerTests {
    private func tracker(_ sounds: [Int16]...) -> SilenceTracker {
        var tracker = SilenceTracker()
        sounds.forEach { tracker.append($0) }
        return tracker
    }

    @Test func steadyRoomNoiseAfterSpeechIsCertainSilence() {
        let tracker = tracker(speech(1), room(1))
        #expect(tracker.isOnlySilence(since: 16_000))
        #expect(!tracker.isOnlySilence(since: 15_000))
    }

    @Test func quietLastWordIsNeverCertainSilence() {
        #expect(!tracker(speech(1), room(0.5), quietWord(), room(0.5)).isOnlySilence(since: 16_000))
    }

    /// The word has only just begun: less than one 20 ms slice of it exists.
    @Test func wordStartingInTheLastMomentIsNoticed() {
        #expect(!tracker(speech(1), room(0.5), speech(0.01)).isOnlySilence(since: 16_000))
    }

    /// With no quiet moment to compare against, soft speech must not become the
    /// definition of silence.
    @Test func softSpeechFromTheFirstMomentIsNotSilence() {
        #expect(!tracker(noise(1, level: -42)).isOnlySilence(since: 0))
        #expect(!tracker(noise(0.5, level: -50), room(1)).isOnlySilence(since: 0))
    }

    @Test func mutedMicrophoneIsSilence() {
        #expect(tracker([Int16](repeating: 0, count: 16_000)).isOnlySilence(since: 0))
    }

    @Test(arguments: [-65.0, -55, -48])
    func pauseIsFoundInQuietAndNoisyRooms(background: Double) {
        var tracker = tracker(noise(1, level: background), speech(1), noise(0.2, level: background))
        #expect(!tracker.hasPause(ofSamples: 4_800))
        tracker.append(noise(0.2, level: background))
        #expect(tracker.hasPause(ofSamples: 4_800))
    }

    /// The soft middle of a quiet sentence, such as "sh" or a trailing word, is not a pause.
    /// Live Stream Mode would type half a sentence there.
    @Test func softSoundsInAQuietSentenceAreNotAPause() {
        var tracker = tracker(room(1), noise(0.5, level: -48))
        for _ in 0..<3 { tracker.append(noise(0.2, level: -53)) }
        #expect(!tracker.hasPause(ofSamples: 4_800))
        tracker.append(room(0.4))
        #expect(tracker.hasPause(ofSamples: 4_800))
    }

    /// Some microphones deliver everything 15 dB quieter than others.
    @Test func aWhisperIsHeardThroughAFaintMicrophone() {
        let tracker = tracker(noise(1, level: -76), noise(1, level: -63), noise(0.5, level: -76))
        #expect(tracker.speechSampleCount >= 15_000)
        #expect(tracker.hasPause(ofSamples: 4_800))
    }

    /// A fan or a fridge can be louder than the whisper, but it is much lower.
    @Test func aWhisperIsHeardAboveAHum() {
        let hum = (0..<48_000).map { Int16(260 * sin(2 * .pi * 100 * Double($0) / 16_000)) }
        let whisper = room(1) + noise(1, level: -50) + room(1)
        let tracker = tracker(zip(hum, whisper).map { $0 + $1 })
        #expect(tracker.speechSampleCount >= 14_000)
        #expect(tracker.hasPause(ofSamples: 14_400))
    }

    /// Every 20 ms that speech seems to last longer are 20 ms more to wait for the text.
    @Test func theEndOfSpeechIsNotNoticedLate() {
        #expect(tracker(room(0.5), speech(1), room(0.5)).lastSpeechEnd == 24_000)
    }

    /// People speak the instant they press the key, before the room was ever heard. A deep
    /// voice has little of the hiss that whispers are recognised by.
    @Test func aDeepVoiceIsHeardFromTheFirstMoment() {
        let deep = (0..<16_000).map { Int16(4_000 * sin(2 * .pi * 120 * Double($0) / 16_000)) }
        #expect(tracker(deep).speechSampleCount == 16_000)
    }

    @Test func roomNoiseAloneIsNotAPauseAfterSpeech() {
        #expect(!tracker(room(3)).hasPause(ofSamples: 4_800))
    }
}

struct VoiceCheckTests {
    /// 8 dB above the room is about as quiet as a voice can be and still be understood.
    @Test(arguments: [-20.0, -40, -52])
    func hearsLoudAndQuietVoices(level: Double) {
        #expect(VoiceCheck.hearsVoice(in: room(0.5) + voice(0.5, level: level) + room(0.5)))
    }

    /// A knock or a cough can ring with a pitch, but not for as long as a word.
    @Test(arguments: [(0.05, false), (0.25, true)])
    func aPitchCountsOnlyIfItLasts(seconds: Double, isVoice: Bool) {
        let sound = room(0.5) + voice(seconds, level: -25) + room(0.5)
        #expect(VoiceCheck.hearsVoice(in: sound) == isVoice)
    }

    @Test(arguments: [-60.0, -45, -25])
    func steadyNoiseIsNotAVoice(level: Double) {
        #expect(!VoiceCheck.hearsVoice(in: noise(20, level: level)))
    }

    @Test func clicksAndRumbleAreNotAVoice() {
        let clicks = (0..<20).flatMap { _ in speech(0.02) + room(0.13) }
        #expect(!VoiceCheck.hearsVoice(in: clicks))
        // A lorry outside: 20 waves a second, far below any voice.
        let rumble = (0..<32_000).map { Int16(3_000 * sin(2 * .pi * 20 * Double($0) / 16_000)) }
        #expect(!VoiceCheck.hearsVoice(in: rumble))
        #expect(!VoiceCheck.hearsVoice(in: [Int16](repeating: 0, count: 32_000)))
    }

    /// The file is read in pieces, and the voice may be anywhere in it.
    @Test func findsAVoiceLateInAFile() throws {
        let folder = try TemporaryFolder()
        let file = try RecordingFile(creating: folder.url.appendingPathComponent("a.wav"))
        try file.append(room(20))
        #expect(try !VoiceCheck.hearsVoice(in: file.url))
        try file.append(voice(0.3, level: -40))
        #expect(try VoiceCheck.hearsVoice(in: file.url))
    }
}

struct DraftPolicyTests {
    private let policy = DraftPolicy()
    private var paused: SilenceTracker {
        var tracker = SilenceTracker()
        tracker.append(speech(1) + room(0.5))
        return tracker
    }

    @Test func draftsOncePerPauseAndOneAtATime() {
        #expect(policy.shouldDraft(paused, draftedSamples: 0, draftInFlight: false))
        #expect(!policy.shouldDraft(paused, draftedSamples: 0, draftInFlight: true))
        #expect(!policy.shouldDraft(paused, draftedSamples: 20_000, draftInFlight: false))
    }

    @Test func doubtfulDraftsAreNotUsed() {
        func canUse(_ draft: Transcript) -> Bool {
            policy.canUse(draft, coveringSamples: 20_000, of: paused)
        }
        #expect(canUse(Transcript(text: "Hello.")))
        #expect(!canUse(Transcript(text: "Hello.", hitLimit: true)))
        #expect(!canUse(Transcript(text: " ")))
    }
}

struct RealPauseTests {
    private func tracker(_ sound: [Int16]) -> SilenceTracker {
        var tracker = SilenceTracker()
        tracker.append(sound)
        return tracker
    }

    @Test func onlyARealPauseMayBeCut() {
        #expect(tracker(speech(1) + room(0.3)).endsInRealPause)
        // Headphones may send nothing at all between two words.
        #expect(tracker(speech(1) + nothing(0.3)).endsInRealPause)
        #expect(!tracker(speech(1) + room(0.1)).endsInRealPause)
        #expect(!tracker(speech(1) + noise(0.3, level: -41)).endsInRealPause)
        #expect(!tracker(nothing(1)).endsInRealPause)
    }

    /// What is left out before a clause must end before the quietest word begins.
    @Test func certainSilenceEndsBeforeAQuietWord() {
        let sound = tracker(speech(1) + room(1) + quietWord() + room(1))
        #expect(sound.certainSilence(from: 16_000) == 16_000)
        #expect(sound.certainSilence(from: 20_000) == 12_000)
        #expect(sound.certainSilence(from: 33_000) == 0)
    }

    @Test func aClipHoldsExactlyTheSoundAskedFor() throws {
        let folder = try TemporaryFolder()
        let file = try RecordingFile(creating: folder.url.appendingPathComponent("a.wav"))
        let sound = speech(1)
        try file.append(sound)
        let copy = folder.url.appendingPathComponent("b.draft")
        try file.writeClip(4_000..<9_000, to: copy)
        #expect(try statedSampleCount(copy) == 5_000)
        let bytes = try Data(contentsOf: copy).dropFirst(44)
        #expect(bytes == sound[4_000..<9_000].withUnsafeBytes { Data($0) })
        #expect(throws: (any Error).self) { try file.writeClip(4_000..<20_000, to: copy) }
    }
}
