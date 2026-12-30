import Observation

@MainActor
@Observable
final class PillModel {
    enum Phase: Equatable {
        case listening
        case processing
        case message(PillMessage)
    }

    static let barCount = 22

    var phase = Phase.listening
    var isHandsFree = false
    /// The latest loudness values from 0 to 1, oldest first.
    private(set) var levels = [Float](repeating: 0, count: barCount)

    func add(level: Float) {
        levels.removeFirst()
        levels.append(level)
    }

    func clearLevels() { levels = [Float](repeating: 0, count: Self.barCount) }
}
