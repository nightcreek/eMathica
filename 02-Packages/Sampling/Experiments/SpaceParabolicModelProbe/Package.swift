// swift-tools-version: 6.2
import Foundation
import PackageDescription

guard let spaceFeaturePackage = ProcessInfo.processInfo.environment["EMATHICA_SPACEFEATURE_PACKAGE"] else {
    fatalError("Set EMATHICA_SPACEFEATURE_PACKAGE to the SpaceFeature package path being inspected.")
}

let package = Package(
    name: "SpaceParabolicModelProbe",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: spaceFeaturePackage)
    ],
    targets: [
        .executableTarget(
            name: "Probe",
            dependencies: [.product(name: "SpaceFeature", package: "SpaceFeature")]
        )
    ]
)
