// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MathSemantics",
    products: [
        .library(name: "MathSemantics", targets: ["MathSemantics"]),
    ],
    targets: [
        .target(name: "MathSemantics"),
        .testTarget(name: "MathSemanticsTests", dependencies: ["MathSemantics"]),
    ]
)
