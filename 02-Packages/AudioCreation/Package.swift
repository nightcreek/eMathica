// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AudioCreation",
    products: [
        .library(name: "AudioCreation", targets: ["AudioCreation"]),
    ],
    dependencies: [
        .package(path: "../Document"),
    ],
    targets: [
        .target(name: "AudioCreation"),
        .testTarget(
            name: "AudioCreationTests",
            dependencies: [
                "AudioCreation",
                .product(name: "DocumentRuntime", package: "Document"),
            ]
        ),
    ]
)
