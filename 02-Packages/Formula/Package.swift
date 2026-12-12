// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Formula",
    products: [
        .library(name: "Formula", targets: ["Formula"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "Formula",
            dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]
        ),
        .testTarget(
            name: "FormulaTests",
            dependencies: [
                "Formula",
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
    ]
)
