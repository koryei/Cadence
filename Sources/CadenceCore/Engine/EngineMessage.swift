import Foundation

/// How a running engine got at the speech model.
enum EngineWeights: String {
    /// It reads the prepared file in place.
    case mapped
    /// The prepared file was missing or did not fit, so it loaded the model as usual.
    case copied
}

/// One line from the engine, as described in PLAN.md.
enum EngineMessage: Equatable {
    /// `weights` is nil unless the engine was given a prepared file.
    case ready(weights: EngineWeights?)
    case result(id: Int, Transcript)
    /// Without an id, the problem concerns the engine as a whole.
    case error(id: Int?, message: String)
    /// Something a newer engine may send that this version does not know.
    case unknown

    /// Decoding skips fields that are not listed here.
    private struct Event: Decodable { let event: String }
    private struct Ready: Decodable { let weights: String? }
    private struct Result: Decodable {
        let id: Int
        let text: String
        let no_speech: Double
        let hit_limit: Bool
    }
    private struct Failure: Decodable {
        let id: Int?
        let message: String
    }

    init(line: Data) throws {
        let decoder = JSONDecoder()
        switch try decoder.decode(Event.self, from: line).event {
        case "ready":
            let weights = try decoder.decode(Ready.self, from: line).weights
            self = .ready(weights: weights.flatMap(EngineWeights.init))
        case "result":
            let result = try decoder.decode(Result.self, from: line)
            self = .result(
                id: result.id,
                Transcript(
                    text: result.text, noSpeechProbability: result.no_speech,
                    hitLimit: result.hit_limit))
        case "error":
            let failure = try decoder.decode(Failure.self, from: line)
            self = .error(id: failure.id, message: failure.message)
        default:
            self = .unknown
        }
    }
}
