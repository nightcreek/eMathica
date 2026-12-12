// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SamplingContractConsumer",
    dependencies: [
        .package(path: "../.."),
        .package(path: "../../../MathSemantics"),
    ],
    targets: [
        .executableTarget(name: "ContractConsumer", dependencies: [
            .product(name: "Sampling", package: "Sampling"),
            .product(name: "MathSemantics", package: "MathSemantics"),
        ]),
    ]
)
