// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cadence",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CadenceCleanup", targets: ["CadenceCleanup"]),
        // Turns what was said into what a writer would have typed: figures,
        // money, dates, times, corrections and spoken commands.
        .library(name: "CadenceFormatting", targets: ["CadenceFormatting"]),
        .library(name: "CadenceCore", targets: ["CadenceCore"]),
        // Names and brands, fixed after transcription by sound and by context.
        .library(name: "CadenceRespell", targets: ["CadenceRespell"]),
        .library(name: "CadenceMac", targets: ["CadenceMac"]),
    ],
    targets: [
        .target(name: "CadenceCleanup"),
        .testTarget(name: "CadenceCleanupTests", dependencies: ["CadenceCleanup"]),
        .target(name: "CadenceFormatting"),
        .testTarget(name: "CadenceFormattingTests", dependencies: ["CadenceFormatting"]),
        .target(name: "CadenceCore"),
        .testTarget(name: "CadenceCoreTests", dependencies: ["CadenceCore"]),
        // The list of names is a data file, so that it can be read and checked
        // without reading Swift. It becomes part of the program itself, because a
        // separate resource bundle would have to be copied into Cadence.app, and
        // the app would crash without it. The README sits with the code it
        // explains, so SwiftPM is told it is documentation.
        .target(
            name: "CadenceRespell", exclude: ["README.md"],
            resources: [.embedInCode("Resources/proper-nouns.txt")]),
        .testTarget(name: "CadenceRespellTests", dependencies: ["CadenceRespell"]),
    ]
)

// The Mac parts need Apple's frameworks. Their decisions are kept apart in
// "Rules" folders without any framework, so Linux can build and test those too.
#if os(macOS)
    let macOnly: (sources: [String], tests: [String]) = ([], [])
    package.products.append(.executable(name: "Cadence", targets: ["Cadence"]))
    package.targets += [
        .executableTarget(
            name: "Cadence",
            dependencies: ["CadenceCleanup", "CadenceCore", "CadenceFormatting", "CadenceMac"]),
        .testTarget(name: "CadenceTests", dependencies: ["Cadence"]),
    ]
#else
    let macOnly = (
        sources: ["Audio", "Context", "Input", "Insertion", "Model", "Network", "System", "Update"],
        tests: ["Mac"]
    )
#endif

package.targets += [
    .target(
        name: "CadenceMac",
        dependencies: ["CadenceCleanup", "CadenceCore", "CadenceFormatting", "CadenceRespell"],
        exclude: macOnly.sources),
    .testTarget(name: "CadenceMacTests", dependencies: ["CadenceMac"], exclude: macOnly.tests),
]
