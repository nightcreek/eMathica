// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DocumentPartitionPrototype",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DocumentPartitionPrototype", targets: ["DocumentPartitionPrototype"])
    ],
    targets: [
        .target(name: "DocumentPartitionPrototype"),
        .testTarget(
            name: "DocumentPartitionPrototypeTests",
            dependencies: ["DocumentPartitionPrototype"]
        )
    ]
)
