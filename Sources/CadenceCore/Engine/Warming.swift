/// Small pieces of work for the engine while the dictation key is held.
///
/// The graphics processor slows down while it waits for the person to finish
/// speaking, which makes the first real work afterwards slower. Asking it for a
/// little now and then may prevent that. Whether it does is not measured yet, so
/// Cadence only does this when asked to in its settings file.
public struct Warming: Codable, Sendable, Equatable {
    /// How long to wait between two pieces of work.
    public let everyMilliseconds: Int
    /// The size of each piece, about 0.6 ms of work for each count.
    public let count: Int

    /// Nil outside the limits. A real request has to wait for a piece that is
    /// already under way, so pieces stay small.
    public init?(everyMilliseconds: Int, count: Int) {
        guard (50...1_000).contains(everyMilliseconds), (1...20).contains(count) else {
            return nil
        }
        self.everyMilliseconds = everyMilliseconds
        self.count = count
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let valid = Warming(
                everyMilliseconds: try values.decode(Int.self, forKey: .everyMilliseconds),
                count: try values.decode(Int.self, forKey: .count))
        else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: values.codingPath, debugDescription: "Outside the limits"))
        }
        self = valid
    }
}
