// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PublicSamplingAPIDesign",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../../MathSemantics"),
    ],
    targets: [
        .target(name: "PublicSamplingAPIDesign", dependencies: [
            .product(name: "MathSemantics", package: "MathSemantics"),
        ]),
        .testTarget(name: "PublicSamplingAPIDesignTests", dependencies: [
            "PublicSamplingAPIDesign",
            .product(name: "MathSemantics", package: "MathSemantics"),
        ]),
    ]
)
