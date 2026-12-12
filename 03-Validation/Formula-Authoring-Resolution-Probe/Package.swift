// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FormulaAuthoringResolutionProbe",
    dependencies: [
        .package(path: "../../02-Packages/Formula"),
    ],
    targets: [
        .testTarget(
            name: "FormulaAuthoringResolutionProbeTests",
            dependencies: [.product(name: "Formula", package: "Formula")]
        ),
    ]
)
