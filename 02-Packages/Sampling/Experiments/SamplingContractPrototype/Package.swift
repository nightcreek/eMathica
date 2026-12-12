// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SamplingContractPrototype",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../.."),
        .package(path: "../../../MathSemantics"),
        .package(path: "../SpaceSurfacePrototype"),
    ],
    targets: [
        .target(name: "SamplingContractPrototype", dependencies: [
            .product(name: "Sampling", package: "Sampling"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "SpaceSurfacePrototype", package: "SpaceSurfacePrototype"),
        ]),
        .testTarget(name: "SamplingContractPrototypeTests", dependencies: [
            "SamplingContractPrototype",
            .product(name: "Sampling", package: "Sampling"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "SpaceSurfacePrototype", package: "SpaceSurfacePrototype"),
        ]),
    ]
)
