// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DataFeature",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "DataFeature", targets: ["DataFeature"])],
    dependencies: [
        .package(path: "../DataAnalysis"),
        .package(path: "../MathSemantics"),
        .package(path: "../NumericalComputation"),
    ],
    targets: [
        .target(name: "DataFeature", dependencies: [
            .product(name: "DataAnalysis", package: "DataAnalysis"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "NumericalComputation", package: "NumericalComputation"),
        ]),
        .testTarget(
            name: "DataFeatureTests",
            dependencies: ["DataFeature", .product(name: "DataAnalysis", package: "DataAnalysis")]
        ),
    ]
)
