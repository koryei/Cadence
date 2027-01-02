import Foundation

/// The clips of a speed run, and where their sound is.
public struct SpeedClip: Sendable {
    /// "1.5 s" and so on, or "classic".
    public let group: String
    public let clip: Clip
    public let file: URL
}

/// Exactly what one run of PerfBench will do, decided before anything starts.
public struct PerfPlan: Sendable {
    /// Quick runs use fewer long clips, because those take the most time.
    private static let quickClips = ["1.5": 5, "5": 2, "15": 1, "20": 1, "paused": 1, "classic": 4]
    private static let quickAccuracyClips = 36
    private static let pausedSpeedClips = 12
    private static let burstsInARow = 6

    public let speed: [SpeedClip]
    /// Rows of 1.5 second clips spoken shortly after each other.
    public let burstRows: [[SpeedClip]]
    public let accuracy: [AccuracyClip]
    private let paused: [AccuracyClip]
    private let settings: PerfSettings

    public init(_ settings: PerfSettings) throws {
        self.settings = settings
        let isQuick = settings.mode == .quick
        let groups = try Self.load(settings)
        func picks(_ name: String) -> [SpeedClip] {
            let all = groups[name] ?? []
            return isQuick ? all.spread(Self.quickClips[name] ?? 0) : all
        }
        speed = settings.lengths.flatMap(picks)
        let bursts = groups["1.5"] ?? []
        let rows = stride(from: 0, to: bursts.count, by: Self.burstsInARow).map {
            Array(bursts[$0..<min($0 + Self.burstsInARow, bursts.count)])
        }
        burstRows = isQuick ? Array(rows.prefix(1)) : rows
        let half = try AccuracyClip.load(from: settings.manifests.appendingPathComponent("accuracy.json"))
            .filter { $0.split == settings.split }
        accuracy = isQuick ? half.spread(Self.quickAccuracyClips) : half
        let pairs = try AccuracyClip.load(from: settings.manifests.appendingPathComponent("paused.json"))
            .filter { $0.split == settings.split }
        paused = isQuick ? pairs.spread(Self.quickAccuracyClips / 2) : pairs
        guard !paused.isEmpty, !speed.isEmpty, !burstRows.isEmpty, !accuracy.isEmpty else {
            throw BenchError("the manifests in \(settings.manifests.path) list too few clips")
        }
    }

    /// Clips by group, in the order of their manifests.
    private static func load(_ settings: PerfSettings) throws -> [String: [SpeedClip]] {
        var groups: [String: [SpeedClip]] = [:]
        for clip in try ClipManifest.load(from: settings.manifests.appendingPathComponent("speed.json")) {
            let name = "\(clip.targetSeconds)".replacingOccurrences(of: ".0", with: "")
            groups[name, default: []].append(
                SpeedClip(group: "\(name) s", clip: clip, file: settings.clips.appendingPathComponent("speed/\(clip.id).wav")))
        }
        // Never the clips that count as the accuracy result.
        groups["paused"] = try AccuracyClip.load(from: settings.manifests.appendingPathComponent("paused.json"))
            .filter { $0.split == .tune }.spread(pausedSpeedClips).map {
                SpeedClip(
                    group: "paused",
                    clip: Clip(
                        id: $0.id, speaker: $0.speaker, targetSeconds: $0.durationSeconds,
                        durationSeconds: $0.durationSeconds, transcript: $0.transcript, wavSHA256: ""),
                    file: settings.clips.appendingPathComponent("paused/\($0.id).wav"))
            }
        if settings.lengths.contains("classic") {
            groups["classic"] = try ClipManifest.load(from: settings.manifests.appendingPathComponent("manifest.json")).map {
                SpeedClip(group: "classic", clip: $0, file: settings.classicClips.appendingPathComponent("\($0.id).wav"))
            }
        }
        return groups
    }

    public func accuracyClips(in set: AccuracySet) -> [AccuracyClip] { set == .paused ? paused : accuracy }

    public func accuracyFile(_ clip: AccuracyClip, in set: AccuracySet) -> URL {
        settings.clips.appendingPathComponent("\(set.rawValue)/\(clip.id).wav")
    }

    /// The first sound file that is missing, if any.
    public func missingFile() -> URL? {
        var files: [URL] = []
        if settings.parts.contains(.speed) { files += speed.map(\.file) }
        if !settings.parts.isDisjoint(with: [.bursts, .cold]) { files += burstRows.joined().map(\.file) }
        if settings.parts.contains(.accuracy) {
            files += settings.sets.flatMap { set in accuracyClips(in: set).map { accuracyFile($0, in: set) } }
        }
        return files.first { !FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Rough minutes for each part. Speech takes as long as it lasts; the other
    /// figures are allowances for starting the engine, answering and settling.
    public func estimatedMinutes() -> [(part: PerfSettings.Part, minutes: Double)] {
        let sides = Double(settings.sides.count)
        func seconds(_ part: PerfSettings.Part) -> Double {
            switch part {
            case .resampling: return 5
            case .cold: return Double(settings.coldRuns) * 6 * sides
            case .speed:
                let round = speed.reduce(0) { $0 + $1.clip.durationSeconds + 0.3 + settings.settleSeconds }
                return (round * Double(settings.rounds) + 3) * sides
            case .bursts:
                let row = Double(burstRows.joined().count) * 1.5 + Double(burstRows.count) * (0.5 + settings.settleSeconds)
                return settings.gapsMs.reduce(0) { $0 + row + Double(burstRows.joined().count) * $1 / 1000 } * sides
            case .accuracy:
                return Double(settings.sets.reduce(0) { $0 + accuracyClips(in: $1).count }) * 0.6 * sides
            }
        }
        return PerfSettings.Part.allCases.filter(settings.parts.contains).map { ($0, seconds($0) / 60) }
    }
}

/// Fair turns. Whoever goes first swaps on every item, and starts the other way
/// round in the next round, so neither side always gets the cooler computer.
public enum Turns {
    public static func order<Item>(_ sides: [Item], item: Int, round: Int) -> [Item] {
        (item + round).isMultiple(of: 2) ? sides : sides.reversed()
    }
}
