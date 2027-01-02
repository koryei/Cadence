// swift-tools-version: 6.0
import PackageDescription

// PerfBench can compare two versions of Cadence's own code. The second one is
// built by pointing this at another checkout; see scripts/build_worker.sh.
let cadence = Context.environment["CADENCE_SOURCE"] ?? ".."

// The Mac parts need Apple's frameworks. Everything else also builds on Linux,
// where the logic is tested and PerfBench can be tried with a pretend engine.
#if os(macOS)
    let macOnly: [String] = []
#else
    let macOnly = ["Mac"]
#endif

let package = Package(
    name: "CadenceBench",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Cadence", path: cadence)],
    targets: [
        // Pure logic and measuring tools, with no windows or arguments.
        // The spelling variants are a data file, so that the list can be read
        // and checked without reading Swift.
        // Copied by name, not as a folder: Apple's command line tools put a
        // folder one level deeper than Xcode does, where it is not found.
        .target(name: "BenchCore", exclude: macOnly, resources: [.copy("Resources/spelling-variants.txt")]),
        .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore"], exclude: macOnly),
        // Runs clips through the app's own dictation code and notes the times.
        .target(
            name: "BenchKit",
            dependencies: [
                "BenchCore",
                .product(name: "CadenceCleanup", package: "Cadence"),
                .product(name: "CadenceCore", package: "Cadence"),
                .product(name: "CadenceFormatting", package: "Cadence"),
            ]),
        .testTarget(name: "BenchKitTests", dependencies: ["BenchKit"]),
        // Replays clips at speaking speed; the source of the figures in GOALS.md.
        .executableTarget(name: "SessionBench", dependencies: ["BenchCore", "BenchKit"]),
        // The performance benchmark: chooses the order, samples memory, reports.
        .executableTarget(
            name: "PerfBench",
            dependencies: ["BenchCore", .product(name: "CadenceCore", package: "Cadence")]),
        // Hosts Cadence's code for PerfBench, one process for each side.
        .executableTarget(
            name: "AppWorker",
            dependencies: ["BenchCore", "BenchKit", .product(name: "CadenceMac", package: "Cadence")],
            exclude: macOnly),
        // Tidies saved transcripts the way the app does, to measure the difference.
        .executableTarget(
            name: "TidyTranscripts",
            dependencies: [
                .product(name: "CadenceCleanup", package: "Cadence"),
                .product(name: "CadenceFormatting", package: "Cadence"),
                .product(name: "CadenceMac", package: "Cadence"),
                .product(name: "CadenceRespell", package: "Cadence"),
            ]),
        // Takes memory away from everything else, up to a safe limit.
        .executableTarget(name: "MemoryHog", dependencies: ["BenchCore"]),
    ]
)

#if os(macOS)
    package.targets += [
        // The first benchmark: the engine alone, started after release.
        .executableTarget(name: "LatencyBench", dependencies: ["BenchCore"]),
        // A small window with a text field, standing in for "some other app".
        .executableTarget(name: "InsertTarget", dependencies: ["BenchCore"]),
        // Plays the same clips into real dictation apps and times what they say.
        .executableTarget(name: "RivalBench", dependencies: ["BenchCore"]),
    ]
#endif
