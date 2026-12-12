// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlaneRealtimePlotApp",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../02-Packages/PlaneFeature"),
    ],
    targets: [
        .executableTarget(
            name: "PlaneRealtimePlotApp",
            dependencies: [.product(name: "PlaneFeatureApple", package: "PlaneFeature")]
        )
    ]
)
