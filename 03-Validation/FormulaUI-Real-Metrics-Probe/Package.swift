// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FormulaUIRealMetricsProbe",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../02-Packages/Formula"),
        .package(path: "../../02-Packages/FormulaUI"),
    ],
    targets: [
        .testTarget(
            name: "FormulaUIRealMetricsProbeTests",
            dependencies: [
                .product(name: "Formula", package: "Formula"),
                .product(name: "FormulaUI", package: "FormulaUI"),
            ]
        ),
    ]
)
