// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SpaceSurfacePrototype",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SpaceSurfacePrototype", targets: ["SpaceSurfacePrototype"]),
        .executable(name: "space-surface-bench", targets: ["SpaceSurfaceBench"]),
    ],
    dependencies: [
        .package(path: "../../../MathSemantics"),
    ],
    targets: [
        .target(name: "SpaceSurfacePrototype", dependencies: [
            .product(name: "MathSemantics", package: "MathSemantics"),
        ]),
        .executableTarget(name: "SpaceSurfaceBench", dependencies: ["SpaceSurfacePrototype"]),
        .executableTarget(name: "SpaceMemoryProbe", dependencies: ["SpaceSurfacePrototype"]),
        .testTarget(name: "SpaceSurfacePrototypeTests", dependencies: ["SpaceSurfacePrototype"]),
    ]
)
