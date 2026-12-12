// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Sampling",
    products: [
        .library(name: "Sampling", targets: ["Sampling"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(name: "Sampling", dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]),
        .testTarget(name: "SamplingTests", dependencies: ["Sampling", .product(name: "MathSemantics", package: "MathSemantics")]),
    ]
)
