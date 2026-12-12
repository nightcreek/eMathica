// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PlaneSamplingProviderOperation",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PlaneSamplingProviderOperation", targets: ["PlaneSamplingProviderOperation"]),
        .library(name: "PluginProviderWireSession", targets: ["PluginProviderWireSession"]),
    ],
    dependencies: [
        .package(path: "../../../../PlaneFeature"),
        .package(path: "../../../../PluginSystem"),
    ],
    targets: [
        .target(
            name: "PlaneSamplingProviderOperation",
            dependencies: [
                .product(name: "PlaneFeature", package: "PlaneFeature"),
                .product(name: "PluginSystemWire", package: "PluginSystem"),
            ]
        ),
        .target(
            name: "PluginProviderWireSession",
            dependencies: [
                .product(name: "PluginSystemWire", package: "PluginSystem"),
            ]
        ),
        .testTarget(
            name: "PlaneSamplingProviderOperationTests",
            dependencies: [
                "PlaneSamplingProviderOperation",
                .product(name: "PlaneFeature", package: "PlaneFeature"),
            ]
        ),
        .testTarget(
            name: "PluginProviderWireSessionTests",
            dependencies: [
                "PluginProviderWireSession",
                .product(name: "PluginSystemWire", package: "PluginSystem"),
            ]
        ),
    ]
)
