// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SamplingMathStress",
    dependencies: [
        .package(path: "../../02-Packages/Sampling"),
        .package(path: "../../02-Packages/MathSemantics"),
    ],
    targets: [
        .executableTarget(
            name: "SamplingMathStress",
            dependencies: [
                .product(name: "Sampling", package: "Sampling"),
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
    ]
)
