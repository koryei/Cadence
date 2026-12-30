// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cadence",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CadenceCleanup", targets: ["CadenceCleanup"])
    ],
    targets: [
        .target(name: "CadenceCleanup"),
        .testTarget(name: "CadenceCleanupTests", dependencies: ["CadenceCleanup"]),
    ]
)
