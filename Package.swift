// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cadence",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CadenceCleanup", targets: ["CadenceCleanup"]),
        // Turns what was said into what a writer would have typed: figures,
        // money, dates, times, corrections and spoken commands. Nothing depends
        // on it yet: the app does not call it. See the seam in
        // Sources/CadenceMac/Rules/VocabularyStore.swift.
        .library(name: "CadenceFormatting", targets: ["CadenceFormatting"]),
        .library(name: "CadenceCore", targets: ["CadenceCore"]),
        .library(name: "CadenceMac", targets: ["CadenceMac"]),
    ],
    targets: [
        .target(name: "CadenceCleanup"),
        .testTarget(name: "CadenceCleanupTests", dependencies: ["CadenceCleanup"]),
        .target(name: "CadenceFormatting"),
        .testTarget(name: "CadenceFormattingTests", dependencies: ["CadenceFormatting"]),
        .target(name: "CadenceCore"),
        .testTarget(name: "CadenceCoreTests", dependencies: ["CadenceCore"]),
    ]
)

// The Mac parts need Apple's frameworks. Their decisions are kept apart in
// "Rules" folders without any framework, so Linux can build and test those too.
#if os(macOS)
    let macOnly: (sources: [String], tests: [String]) = ([], [])
    package.products.append(.executable(name: "Cadence", targets: ["Cadence"]))
    package.targets += [
        .executableTarget(
            name: "Cadence", dependencies: ["CadenceCleanup", "CadenceCore", "CadenceMac"]),
        .testTarget(name: "CadenceTests", dependencies: ["Cadence"]),
    ]
#else
    let macOnly = (
        sources: ["Audio", "Input", "Insertion", "Model", "Network", "System", "Update"],
        tests: ["Mac"]
    )
#endif

package.targets += [
    .target(
        name: "CadenceMac", dependencies: ["CadenceCleanup", "CadenceCore"],
        exclude: macOnly.sources),
    .testTarget(name: "CadenceMacTests", dependencies: ["CadenceMac"], exclude: macOnly.tests),
]
