// Hosts Cadence's own dictation code for PerfBench, in a process of its own so
// that its memory can be measured without the benchmark's. It reads one command
// per line and answers each with one line. It ends when its input closes.
import BenchCore
import BenchKit
import Foundation

struct WorkerOptions {
    var engine = URL(fileURLWithPath: "/")
    var model = URL(fileURLWithPath: "/")
    var route = PerfSettings.Route.own
    var joinsClauses = false
    /// The other program that is meant to receive the text.
    var target: Int32?

    init(_ arguments: [String]) throws {
        var remaining = arguments[...]
        while let option = remaining.popFirst() {
            guard let value = remaining.popFirst() else { throw BenchError("\(option) needs a value") }
            switch option {
            case "--engine": engine = URL(fileURLWithPath: value)
            case "--model": model = URL(fileURLWithPath: value)
            case "--insert": route = PerfSettings.Route(rawValue: value) ?? .own
            case "--clauses": joinsClauses = value == "on"
            case "--target": target = Int32(value)
            default: throw BenchError("unknown option \(option)")
            }
        }
    }
}

func answer(_ reply: WorkerReply) {
    let line = (try? JSONEncoder().encode(reply)) ?? Data(#"{"problem":"cannot encode the reply"}"#.utf8)
    FileHandle.standardOutput.write(line + Data("\n".utf8))
}

func serve(_ options: WorkerOptions, field: any BenchField) async {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cadence-worker-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    do {
        let runner = try DictationRunner(engine: options.engine, model: options.model, field: field, folder: folder,
            joinsClauses: options.joinsClauses)
        // Reading waits, so it has a thread of its own.
        let (lines, input) = AsyncStream.makeStream(of: String.self)
        Thread.detachNewThread {
            while let line = readLine() { input.yield(line) }
            input.finish()
        }
        answer(WorkerReply())
        for await line in lines {
            do {
                let command = try JSONDecoder().decode(WorkerCommand.self, from: Data(line.utf8))
                switch command.action {
                case .dictate: answer(WorkerReply(dictations: try await runner.run(command)))
                case .resample: answer(WorkerReply(resampling: try measureResampling()))
                }
            } catch {
                answer(WorkerReply(problem: "\(error)"))
            }
        }
    } catch {
        answer(WorkerReply(problem: "\(error)"))
    }
}

let options = try WorkerOptions(Array(CommandLine.arguments.dropFirst()))
#if os(macOS)
    runWithWindow(options)
#else
    func measureResampling() throws -> [ResamplingTimes] { [] }
    await serve(options, field: NoField())
#endif
