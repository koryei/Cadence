import AVFAudio
import CoreAudio

/// The microphone macOS currently uses, and how it is configured. If any of
/// this changes, an audio engine prepared earlier no longer fits.
struct InputDevice: Equatable {
    let id: AudioDeviceID
    let sampleRate: Double

    /// Nil if the Mac has no microphone, as with a Mac mini on its own.
    static var current: InputDevice? {
        var id = AudioDeviceID(kAudioObjectUnknown)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard read(kAudioHardwarePropertyDefaultInputDevice, of: system, into: &id),
            id != kAudioObjectUnknown
        else { return nil }
        var sampleRate = 0.0
        guard read(kAudioDevicePropertyNominalSampleRate, of: id, into: &sampleRate) else {
            return nil
        }
        return InputDevice(id: id, sampleRate: sampleRate)
    }

    private static func read<Value: BitwiseCopyable>(
        _ property: AudioObjectPropertySelector, of object: AudioObjectID, into value: inout Value
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: property, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }
}

/// An audio engine connected to one microphone.
///
/// Creating it does the slow preparation without switching the microphone on.
/// Only between `start` and `stop` does macOS show the orange dot.
final class InputUnit {
    enum Failure: Error { case noMicrophone }

    let device: InputDevice
    let sampleRate: Double
    let ring: SampleRing
    private let engine = AVAudioEngine()
    private var observer: (any NSObjectProtocol)?

    /// - Parameter onChange: called on some thread when macOS has stopped the
    ///   engine because the microphone changed or disappeared.
    init(onChange: @escaping @Sendable () -> Void) throws {
        // Asking an engine for its input without a microphone ends the app.
        guard let device = InputDevice.current else { throw Failure.noMicrophone }
        self.device = device
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.noMicrophone }
        sampleRate = format.sampleRate

        // Four seconds, though it is normally emptied every few milliseconds.
        let ring = SampleRing(capacity: Int(format.sampleRate) * 4)
        self.ring = ring
        // A sink receives every small piece of sound as it happens. The more
        // common "tap" collects about a tenth of a second first, and whatever it
        // is still collecting when the key is released would be lost.
        let sink = AVAudioSinkNode { _, frameCount, list in
            let channels = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
            Self.copy(channels, frameCount: Int(frameCount), to: ring)
            return noErr
        }
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
        engine.prepare()

        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in onChange() }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }

    func start() throws {
        _ = ring.takeAll()
        try engine.start()
    }

    /// Switches the microphone off and prepares for the next time.
    func stop() {
        engine.stop()
        engine.prepare()
    }

    /// Runs on the audio thread, so it must not wait for anything. Channels are
    /// averaged: on an audio interface, the voice may be on any of them.
    private static func copy(
        _ channels: UnsafeMutableAudioBufferListPointer, frameCount: Int, to ring: SampleRing
    ) {
        // Normally one buffer for each channel, otherwise all in one buffer.
        guard let first = channels.first, let data = first.mData else { return }
        let samples = data.assumingMemoryBound(to: Float.self)
        let interleaved = Int(first.mNumberChannels)
        if channels.count == 1, interleaved == 1 {
            ring.write(frameCount) { samples[$0] }
        } else if channels.count == 1 {
            ring.write(frameCount) { frame in
                var sum: Float = 0
                for channel in 0..<interleaved { sum += samples[frame * interleaved + channel] }
                return sum / Float(interleaved)
            }
        } else {
            ring.write(frameCount) { frame in
                var sum: Float = 0
                for channel in channels {
                    if let data = channel.mData {
                        sum += data.assumingMemoryBound(to: Float.self)[frame]
                    }
                }
                return sum / Float(channels.count)
            }
        }
    }
}
