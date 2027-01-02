import BenchCore
import CadenceCore
import Foundation

/// Gives every side its model as the app uses it: with the prepared file next to it, which the
/// engine reads in place. Without that file an engine loads the model into its own memory, which
/// takes far more of it than Cadence does.
///
/// Each side has a folder of its own, because a file made by one engine does not fit another.
/// The model in it is only a link. Call `remove` after the run.
final class PreparedModels {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("cadence-prepared-\(UUID().uuidString)")
    private(set) var sides: [Side] = []

    init(_ originals: [Side]) throws {
        for (index, side) in originals.enumerated() {
            let own = folder.appendingPathComponent("\(index)")
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            // The same name, because the app decides by name what an engine can do.
            let model = own.appendingPathComponent(side.model.lastPathComponent)
            try FileManager.default.createSymbolicLink(
                at: model, withDestinationURL: side.model.resolvingSymlinksInPath())
            try Self.prepare(model, with: side.engine)
            if !Self.hasFile(model) { say("\(side.label): this engine made no prepared file, so it will use more memory") }
            sides.append(
                Side(label: side.label, engine: side.engine, worker: side.worker, model: model,
                    joinsClauses: side.joinsClauses))
        }
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// Ask after the run: Cadence deletes a file that its engine could not use.
    static func hasFile(_ model: URL) -> Bool {
        FileManager.default.fileExists(atPath: PreparedWeights.file(for: model).path)
    }

    private static func prepare(_ model: URL, with engine: URL) throws {
        let process = Process()
        process.executableURL = engine
        process.arguments = ["prepare", model.path, PreparedWeights.file(for: model).path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        // An engine from before prepared files refuses, which is not a reason to stop.
        process.waitUntilExit()
    }
}
