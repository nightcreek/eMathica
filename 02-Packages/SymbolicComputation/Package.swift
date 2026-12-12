// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SymbolicComputation",
    products: [
        .library(name: "SymbolicComputation", targets: ["SymbolicComputation"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "SymbolicComputation",
            dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]
        ),
        .testTarget(
            name: "SymbolicComputationTests",
            dependencies: ["SymbolicComputation", .product(name: "MathSemantics", package: "MathSemantics")]
        ),
    ]
)
