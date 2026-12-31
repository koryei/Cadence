import CadenceCore
import Testing

@_spi(Benchmark) @testable import CadenceMac

struct InputTests {
    private let rightOption: UInt = 0x40
    private let leftCommand: UInt = 0x8

    @Test func theHotkeyAloneStartsAndStops() {
        let choice = HotkeyChoice.rightOption
        // Real events carry general flags such as "some Option key" as well.
        #expect(choice.event(keyCode: 61, flags: 0x8_0140) == .down)
        #expect(choice.event(keyCode: 61, flags: 0x100) == .up)
        // The left key next to it is a different key.
        #expect(choice.event(keyCode: 58, flags: 0x8_0120) == .otherKey)
        #expect(choice.event(keyCode: 58, flags: 0x100) == nil)
    }

    @Test func shortcutsDoNotStartARecording() {
        let choice = HotkeyChoice.rightOption
        #expect(choice.event(keyCode: 61, flags: rightOption | leftCommand) == .otherKey)
        #expect(choice.event(keyCode: 55, flags: rightOption | leftCommand) == .otherKey)
        // Caps Lock may simply be on.
        #expect(choice.event(keyCode: 61, flags: rightOption | 0x1_0000) == .down)
    }

    @Test func audioCrossesThreadsInOrder() async {
        let ring = SampleRing(capacity: 1_000)
        let total = 200_000
        let writer = Task.detached {
            var next = 0
            while next < total {
                let count = min(64, total - next)
                let before = ring.lostSamples
                ring.write(count) { Float(next + $0) }
                next += count - (ring.lostSamples - before)
            }
        }
        var received: [Float] = []
        while received.count < total { received += ring.takeAll() }
        await writer.value
        #expect(received == (0..<total).map(Float.init))
    }

    @Test func setupResumesAtTheFirstMissingPiece() {
        var facts = SetupStep.Facts(
            hasStarted: false, hasMicrophone: false, hasAccessibility: false,
            hasAnsweredContacts: false, hasModel: false, hasFinished: false)
        #expect(SetupStep.next(for: facts) == .welcome)
        facts.hasStarted = true
        facts.hasMicrophone = true
        #expect(SetupStep.next(for: facts) == .accessibility)
        facts.hasAccessibility = true
        facts.hasModel = true
        #expect(SetupStep.next(for: facts) == .contacts)
        // Optional, so dictation works without an answer.
        #expect(facts.isReady)
        facts.hasAnsweredContacts = true
        #expect(SetupStep.next(for: facts) == .tryIt)
        facts.hasFinished = true
        #expect(SetupStep.next(for: facts) == nil)
        // People who finished setup in an older version are left in peace.
        facts.hasAnsweredContacts = false
        #expect(SetupStep.next(for: facts) == nil)
        // Permission withdrawn later.
        facts.hasMicrophone = false
        #expect(SetupStep.next(for: facts) == .microphone)
    }
}
