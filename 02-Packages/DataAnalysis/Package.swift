// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DataAnalysis",
    products: [.library(name: "DataAnalysis", targets: ["DataAnalysis"])],
    targets: [
        .target(name: "DataAnalysis"),
        .testTarget(name: "DataAnalysisTests", dependencies: ["DataAnalysis"]),
    ]
)
