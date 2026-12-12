// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DocumentIdentityPrototype",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DocumentIdentityPrototype", targets: ["DocumentIdentityPrototype"]),
        .library(name: "GeometryReferenceContract", targets: ["GeometryReferenceContract"]),
        .library(name: "IdentityGeometryIntegration", targets: ["IdentityGeometryIntegration"])
    ],
    targets: [
        .target(name: "DocumentIdentityPrototype"),
        .target(name: "GeometryReferenceContract"),
        .target(
            name: "IdentityGeometryIntegration",
            dependencies: ["DocumentIdentityPrototype", "GeometryReferenceContract"]
        ),
        .testTarget(
            name: "DocumentIdentityPrototypeTests",
            dependencies: ["DocumentIdentityPrototype", "IdentityGeometryIntegration"]
        )
    ]
)
