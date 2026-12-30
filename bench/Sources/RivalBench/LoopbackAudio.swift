import AVFoundation
import AudioToolbox
import BenchCore
import CoreAudio
import Darwin
import Foundation

/// The sound devices macOS has, and which one is the default input.
enum AudioDevice {
    static func find(named wanted: String) throws -> AudioDeviceID {
        let ids = all()
        for id in ids where name(of: id)?.caseInsensitiveCompare(wanted) == .orderedSame {
            return id
        }
        let known = ids.compactMap { name(of: $0) }.sorted()
        throw BenchError(
            """
            there is no sound device called "\(wanted)". BlackHole 2ch is the one this tool expects: \
            install it from https://existential.audio/blackhole/ and check the name in Audio MIDI Setup. \
            Devices this Mac has: \(known.isEmpty ? "none" : known.joined(separator: ", "))
            """)
    }

    static func all() -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
        else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr
        else { return [] }
        return ids
    }

    static func name(of id: AudioDeviceID) -> String? {
        var address = address(kAudioObjectPropertyName)
        var name = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr else { return nil }
        return name as String
    }

    /// Whether the device can be recorded from. A device with no input channels
    /// would make every clip silent, and every result a guess.
    static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope: kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        let memory = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { memory.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, memory) == noErr else { return false }
        let buffers = UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self))
        return buffers.contains { $0.mNumberChannels > 0 }
    }

    static func defaultInput() -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr
        else { return nil }
        return id
    }

    static func setDefaultInput(_ id: AudioDeviceID) throws {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var device = id
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &device)
        guard status == noErr else {
            throw BenchError(
                "macOS would not make \"\(name(of: id) ?? "the device")\" the default input (error \(status)). Nothing was measured")
        }
    }

    /// The address of a property on the whole system, or on one device.
    static func address(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

/// Remembers the input device that was in use, and puts it back.
///
/// The saved number sits in a plain global rather than behind a lock, because a
/// signal handler cannot take a lock safely: a program that is already crashing
/// must not wait for one. Only the main thread writes it, and it is written
/// before anything that could signal.
enum DefaultInput {
    nonisolated(unsafe) private static var previous: AudioDeviceID = 0

    /// Reads the device in use and remembers it. Call once, before switching.
    static func remember() throws -> AudioDeviceID {
        guard let current = AudioDevice.defaultInput() else {
            throw BenchError("macOS would not say which input device is in use, so it could not be put back")
        }
        previous = current
        return current
    }

    /// Puts the previous device back. Safe to call more than once.
    static func restore() {
        let saved = previous
        guard saved != 0 else { return }
        previous = 0
        var address = AudioDevice.address(kAudioHardwarePropertyDefaultInputDevice)
        var device = saved
        _ = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size),
            &device)
    }

    /// Covers every way out: normal return, a thrown error, Ctrl-C and a crash.
    /// Nothing can cover `kill -9` or a panic, which is why the device is named
    /// in the report as well.
    static func installGuard() {
        _ = atexit(restoreAtExit)
        for number in [SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGSEGV, SIGBUS, SIGABRT, SIGILL] {
            _ = signal(number, restoreAndExit)
        }
    }
}

private func restoreAtExit() { DefaultInput.restore() }

/// Runs in a signal handler, so it only reaches for what needs no lock.
private let restoreAndExit: @convention(c) (Int32) -> Void = { number in
    DefaultInput.restore()
    _exit(128 + number)
}

/// Plays a clip into the virtual device as if someone were speaking into it.
///
/// The sound goes straight to the named device, while the app under test records
/// from the same device because it is the default input for the run. The engine
/// stays open for every clip, so each one starts without waiting for a device.
final class LoopbackPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()

    init(device: AudioDeviceID) throws {
        engine.attach(player)
        guard let unit = engine.outputNode.audioUnit else {
            throw BenchError("the sound engine has no output to play into")
        }
        var id = device
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id,
            UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            let name = AudioDevice.name(of: device) ?? "the device"
            throw BenchError("sound cannot be sent to \"\(name)\" (error \(status)). Nothing was measured")
        }
        engine.prepare()
    }

    /// Plays the file and returns when it has been heard.
    func play(_ url: URL) throws {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw BenchError("\(url.lastPathComponent) could not be read as sound: \(error)")
        }
        guard file.length > 0 else { throw BenchError("\(url.lastPathComponent) holds no sound") }
        let format = file.processingFormat

        // The engine is stopped while its wiring changes: connecting a new
        // format while it runs is how a sound engine is made to crash.
        player.stop()
        engine.stop()
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            throw BenchError("the sound engine would not start: \(error)")
        }

        // The completion handler runs after the last frame was played, which
        // is when the app under test has heard everything.
        let heard = DispatchSemaphore(value: 0)
        player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in heard.signal() }
        player.play()
        let seconds = Double(file.length) / format.sampleRate
        guard heard.wait(timeout: .now() + seconds + 10) == .success else {
            player.stop()
            throw BenchError("\(url.lastPathComponent) did not finish playing")
        }
    }
}
