// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "NumericalComputation",
    products: [
        .library(name: "NumericalComputation", targets: ["NumericalComputation"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "NumericalComputation",
            dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]
        ),
        .testTarget(name: "NumericalComputationTests", dependencies: ["NumericalComputation"]),
    ]
)
