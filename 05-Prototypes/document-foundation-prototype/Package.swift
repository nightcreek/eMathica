// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DocumentFoundationPrototype",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DocumentFoundationModel", targets: ["DocumentFoundationModel"]),
        .library(name: "GeometryFixtureDomain", targets: ["GeometryFixtureDomain"]),
        .library(name: "NotebookFixtureDomain", targets: ["NotebookFixtureDomain"]),
        .library(name: "DocumentFoundationIntegration", targets: ["DocumentFoundationIntegration"]),
        .executable(name: "DocumentFoundationBenchmark", targets: ["DocumentFoundationBenchmark"]),
    ],
    targets: [
        .target(name: "DocumentFoundationModel"),
        .target(name: "GeometryFixtureDomain"),
        .target(name: "NotebookFixtureDomain"),
        .target(
            name: "DocumentFoundationIntegration",
            dependencies: [
                "DocumentFoundationModel",
                "GeometryFixtureDomain",
                "NotebookFixtureDomain",
            ]
        ),
        .executableTarget(
            name: "DocumentFoundationBenchmark",
            dependencies: [
                "DocumentFoundationModel",
                "GeometryFixtureDomain",
                "NotebookFixtureDomain",
                "DocumentFoundationIntegration",
            ]
        ),
        .testTarget(
            name: "DocumentFoundationPrototypeTests",
            dependencies: [
                "DocumentFoundationModel",
                "GeometryFixtureDomain",
                "NotebookFixtureDomain",
                "DocumentFoundationIntegration",
            ]
        ),
    ]
)
