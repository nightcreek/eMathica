// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Document",
    products: [
        .library(name: "DocumentModel", targets: ["DocumentModel"]),
        .library(name: "DocumentRuntime", targets: ["DocumentRuntime"]),
        .library(name: "Document", targets: ["DocumentModel", "DocumentRuntime"]),
    ],
    targets: [
        .target(name: "DocumentModel"),
        .target(name: "DocumentRuntime", dependencies: ["DocumentModel"]),
        .testTarget(name: "DocumentTests", dependencies: ["DocumentModel", "DocumentRuntime"]),
    ]
)
