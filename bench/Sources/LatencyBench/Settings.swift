import BenchCore
import Foundation

/// A labelled file, given on the command line as `label=path`.
struct Labelled {
    let label: String
    let file: URL
}

/// The benchmark's command-line options, checked once at the start.
struct Settings {
    static let usage = """
        usage: LatencyBench --engine LABEL=PATH [--engine ...] --model LABEL=PATH [--model ...]
                            --manifest FILE --clips FOLDER --output PREFIX
                            [--rounds 10] [--seed 1] [--pause 2] [--limit-ms 500]
        Give --engine twice to compare two builds on the same clips in alternating order.
        """

    private(set) var engines: [Labelled] = []
    private(set) var models: [Labelled] = []
    private(set) var manifest = URL(filePath: "")
    private(set) var clips = URL(filePath: "")
    private(set) var output = ""
    private(set) var rounds = 10
    private(set) var seed: UInt64 = 1
    private(set) var pauseSeconds = 2.0
    private(set) var limitMs = 500.0

    init(arguments: [String]) throws {
        var remaining = arguments[...]
        while let option = remaining.popFirst() {
            guard let value = remaining.popFirst() else { throw BenchError("\(option) needs a value\n\(Self.usage)") }
            switch option {
            case "--engine": engines.append(try Self.labelled(value))
            case "--model": models.append(try Self.labelled(value))
            case "--manifest": manifest = try Self.existing(value)
            case "--clips": clips = try Self.existing(value)
            case "--output": output = value
            case "--rounds": rounds = try Self.number(value, for: option)
            case "--seed": seed = try Self.number(value, for: option)
            case "--pause": pauseSeconds = try Self.number(value, for: option)
            case "--limit-ms": limitMs = try Self.number(value, for: option)
            default: throw BenchError("unknown option \(option)\n\(Self.usage)")
            }
        }
        guard !engines.isEmpty, !models.isEmpty, !output.isEmpty, !manifest.path.isEmpty, !clips.path.isEmpty,
              rounds > 0, pauseSeconds >= 0, limitMs > 0 else { throw BenchError(Self.usage) }
    }

    private static func labelled(_ value: String) throws -> Labelled {
        let parts = value.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { throw BenchError("expected LABEL=PATH, got \(value)") }
        return Labelled(label: parts[0], file: try existing(parts[1]))
    }

    private static func existing(_ path: String) throws -> URL {
        guard FileManager.default.fileExists(atPath: path) else { throw BenchError("no such file: \(path)") }
        return URL(filePath: path)
    }

    private static func number<Number: LosslessStringConvertible>(_ value: String, for option: String) throws -> Number {
        guard let number = Number(value) else { throw BenchError("\(option) needs a number, got \(value)") }
        return number
    }
}
