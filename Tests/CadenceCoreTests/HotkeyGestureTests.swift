import Testing

@testable import CadenceCore

struct HotkeyGestureTests {
    private typealias Event = HotkeyGesture.Event
    private typealias Action = HotkeyGesture.Action

    /// Plays events at the given times and returns what they caused.
    private func play(_ events: [(Double, Event)]) -> [Action] {
        var gesture = HotkeyGesture()
        return events.compactMap { gesture.handle($0.1, at: $0.0) }
    }

    @Test func holdingRecordsUntilLetGo() {
        #expect(play([(0, .down), (4, .up)]) == [.start, .finish])
    }

    @Test func recordingStartsOnTheFirstTapOfADoubleTap() {
        // One start only: a second one would drop what was said between the taps.
        let taps: [(Double, Event)] = [(0, .down), (0.1, .up), (0.25, .down), (0.35, .up)]
        #expect(play(taps) == [.start, .handsFree])
        #expect(play(taps + [(60, .down), (60.1, .up)]) == [.start, .handsFree, .finish])
    }

    @Test func aLateTimeoutDoesNotEndHandsFree() {
        let events: [(Double, Event)] = [
            (0, .down), (0.1, .up), (0.25, .down), (0.35, .up), (0.4, .timeout),
        ]
        #expect(play(events) == [.start, .handsFree])
    }

    @Test func aSingleTapDoesNothing() {
        var gesture = HotkeyGesture()
        #expect(gesture.handle(.down, at: 0) == .start)
        #expect(gesture.handle(.up, at: 0.1) == nil)
        #expect(gesture.deadline == 0.4)
        #expect(gesture.handle(.timeout, at: 0.4) == .cancel(.singleTap))
        #expect(!gesture.isActive)
    }

    @Test func holdingTheSecondPressIsHoldingToTalk() {
        #expect(play([(0, .down), (0.1, .up), (0.2, .down), (5, .up)]) == [.start, .finish])
    }

    @Test func typingASpecialCharacterCancelsQuietly() {
        #expect(play([(0, .down), (0.2, .otherKey), (0.3, .up)]) == [.start, .cancel(.typing)])
    }

    /// The person must be told where their words went.
    @Test func brushingAKeyDuringALongDictationIsNotQuiet() {
        #expect(play([(0, .down), (8, .otherKey), (9, .up)]) == [.start, .cancel(.byUser)])
    }

    @Test func typingWhileHandsFreeKeepsRecording() {
        let start: [(Double, Event)] = [(0, .down), (0.1, .up), (0.2, .down), (0.3, .up)]
        // The hotkey is used for a special character, and only then to stop.
        let typing: [(Double, Event)] = [(5, .otherKey), (6, .down), (6.1, .otherKey), (6.2, .up)]
        #expect(play(start + typing) == [.start, .handsFree])
        #expect(play(start + typing + [(9, .down), (9.1, .up)]).last == .finish)
    }

    @Test func escapeCancelsEveryKindOfRecording() {
        #expect(play([(0, .down), (2, .escape), (3, .up)]) == [.start, .cancel(.byUser)])
        let handsFree: [(Double, Event)] = [(0, .down), (0.1, .up), (0.2, .down), (0.3, .up)]
        #expect(play(handsFree + [(5, .escape)]).last == .cancel(.byUser))
        #expect(play([(0, .escape)]).isEmpty)
    }

    /// Recording must not continue unnoticed.
    @Test func sleepAndMissedReleasesFinishTheRecording() {
        #expect(play([(0, .down), (3, .interrupted), (9, .up)]) == [.start, .finish])
        #expect(play([(0, .down), (9, .down), (9.1, .up)]) == [.start, .finish])
    }
}
