// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CadenceBench",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure logic and measuring tools, with no windows or arguments.
        .target(name: "BenchCore"),
        // The command that runs every measurement.
        .executableTarget(name: "LatencyBench", dependencies: ["BenchCore"]),
        // A small window with a text field, standing in for "some other app".
        .executableTarget(name: "InsertTarget"),
        .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore"]),
    ]
)
