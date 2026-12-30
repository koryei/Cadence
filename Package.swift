// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cadence",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CadenceCleanup", targets: ["CadenceCleanup"]),
        .library(name: "CadenceCore", targets: ["CadenceCore"]),
    ],
    targets: [
        .target(name: "CadenceCleanup"),
        .testTarget(name: "CadenceCleanupTests", dependencies: ["CadenceCleanup"]),
        .target(name: "CadenceCore"),
        .testTarget(name: "CadenceCoreTests", dependencies: ["CadenceCore"]),
    ]
)
