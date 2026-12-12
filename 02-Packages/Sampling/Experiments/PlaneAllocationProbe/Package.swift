// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PlaneAllocationProbe",
    dependencies: [
        .package(name: "PlaneFeature", path: "../../../PlaneFeature"),
        .package(name: "MathSemantics", path: "../../../MathSemantics"),
        .package(name: "Sampling", path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "PlaneAllocationProbe",
            dependencies: [
                .product(name: "PlaneFeature", package: "PlaneFeature"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "Sampling", package: "Sampling"),
            ]
        ),
    ]
)
