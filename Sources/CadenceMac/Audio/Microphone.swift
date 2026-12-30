import CadenceCore
import Dispatch
import Foundation

/// Records from the Mac's current microphone.
///
/// If the microphone changes or is unplugged during a dictation, recording
/// carries on with whichever one macOS picks next. Only if none works does the
/// stream end with an error, and the session then uses what it has.
///
/// `@unchecked Sendable`: everything below is used only on `queue`.
public final class Microphone: AudioSource, @unchecked Sendable {
    public enum Failure: LocalizedError {
        case stoppedWorking
        public var errorDescription: String? { "the microphone stopped working." }
    }

    private struct Recording {
        let output: AsyncThrowingStream<[Int16], any Error>.Continuation
        let timer: any DispatchSourceTimer
        var converter: SpeechConverter
        var lastSound = DispatchTime.now()
        var switches = 0
    }

    /// Short enough for a lively waveform.
    private static let readInterval = DispatchTimeInterval.milliseconds(30)
    /// Wireless headsets can need a second or two before the first sound.
    private static let longestWait = 3.0
    private static let mostSwitches = 6

    private let queue = DispatchQueue(label: "Cadence microphone", qos: .userInteractive)
    private var unit: InputUnit?
    /// Tells a change of the current unit from a late message about an old one.
    private var unitMark = UUID()
    private var recording: Recording?

    public init() {}

    /// Does the slow part of starting ahead of time. The microphone stays off.
    /// Call this only once there is permission to use it.
    public func prepare() {
        queue.async { [self] in
            if recording == nil { unit = try? readyUnit() }
        }
    }

    public func start() throws -> AsyncThrowingStream<[Int16], any Error> {
        let (stream, output) = AsyncThrowingStream<[Int16], any Error>.makeStream()
        try queue.sync { try begin(output) }
        return stream
    }

    public func stop() {
        queue.async { [self] in finish() }
    }

    // MARK: - On the queue

    private func begin(_ output: AsyncThrowingStream<[Int16], any Error>.Continuation) throws {
        finish()
        let unit = try startUnit()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        do {
            recording = Recording(
                output: output, timer: timer,
                converter: try SpeechConverter(sampleRate: unit.sampleRate))
        } catch {
            unit.stop()
            throw error
        }
        timer.schedule(deadline: .now() + Self.readInterval, repeating: Self.readInterval)
        timer.setEventHandler { [weak self] in self?.readMore() }
        timer.activate()
    }

    /// The prepared unit, unless the microphone has changed since.
    private func readyUnit() throws -> InputUnit {
        if let unit, unit.device == InputDevice.current { return unit }
        return try newUnit()
    }

    private func newUnit() throws -> InputUnit {
        let mark = UUID()
        let new = try InputUnit { [weak self] in
            guard let self else { return }
            queue.async { self.unitChanged(mark) }
        }
        unitMark = mark
        return new
    }

    private func startUnit() throws -> InputUnit {
        do {
            let ready = try readyUnit()
            unit = ready
            try ready.start()
            return ready
        } catch {
            // A prepared engine can be out of date in ways that only show now.
            unit = nil
            let fresh = try newUnit()
            unit = fresh
            try fresh.start()
            return fresh
        }
    }

    private func unitChanged(_ mark: UUID) {
        guard mark == unitMark else { return }
        if recording != nil {
            switchMicrophone()
        } else {
            unit = nil
            unit = try? readyUnit()
        }
    }

    private func readMore() {
        guard var current = recording, let unit else { return }
        let samples = unit.ring.takeAll()
        if samples.isEmpty {
            if .now() > current.lastSound + Self.longestWait { switchMicrophone() }
            return
        }
        current.lastSound = .now()
        recording = current
        do {
            let converted = try current.converter.convert(samples)
            if !converted.isEmpty { current.output.yield(converted) }
        } catch {
            fail(error)
        }
    }

    /// Takes everything already captured out of the unit and the converter.
    private func drain() {
        // Without a unit, a switch is under way and this has already happened.
        guard let recording, let unit else { return }
        var last = (try? recording.converter.convert(unit.ring.takeAll())) ?? []
        last += (try? recording.converter.finish()) ?? []
        if !last.isEmpty { recording.output.yield(last) }
    }

    /// Continues the same recording with the microphone macOS uses now.
    private func switchMicrophone() {
        guard var current = recording else { return }
        drain()
        unit = nil
        current.switches += 1
        // Until this succeeds there is nothing to read.
        current.lastSound = .now()
        recording = current
        guard current.switches <= Self.mostSwitches else { return fail(Failure.stoppedWorking) }
        do {
            let new = try newUnit()
            current.converter = try SpeechConverter(sampleRate: new.sampleRate)
            recording = current
            unit = new
            try new.start()
        } catch {
            // macOS may need a moment to choose another microphone.
            unit = nil
            let attempt = current.switches
            queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.unit == nil, self.recording?.switches == attempt else { return }
                self.switchMicrophone()
            }
        }
    }

    private func finish() {
        guard let recording else { return }
        drain()
        recording.output.finish()
        end(recording)
    }

    private func fail(_ error: any Error) {
        guard let recording else { return }
        recording.output.finish(throwing: error)
        end(recording)
    }

    private func end(_ finished: Recording) {
        finished.timer.cancel()
        recording = nil
        // After the stream has ended, so that this does not delay the text.
        unit?.stop()
    }
}
