// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FunctionDefinitions",
    products: [
        .library(name: "FunctionDefinitions", targets: ["FunctionDefinitions"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "FunctionDefinitions",
            dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]
        ),
        .testTarget(
            name: "FunctionDefinitionsTests",
            dependencies: [
                "FunctionDefinitions",
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
    ]
)
