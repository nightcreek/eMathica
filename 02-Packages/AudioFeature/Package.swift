// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AudioFeature",
    products: [
        .library(name: "AudioFeature", targets: ["AudioFeature"]),
    ],
    dependencies: [
        .package(path: "../Document"),
        .package(path: "../AudioCreation"),
        .package(path: "../AudioPlayback"),
        .package(path: "../FunctionDefinitions"),
        .package(path: "../NumericalComputation"),
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "AudioFeature",
            dependencies: [
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "AudioCreation", package: "AudioCreation"),
                .product(name: "AudioPlayback", package: "AudioPlayback"),
                .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
        .testTarget(
            name: "AudioFeatureTests",
            dependencies: [
                "AudioFeature",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "AudioCreation", package: "AudioCreation"),
                .product(name: "AudioPlayback", package: "AudioPlayback"),
                .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
    ]
)
