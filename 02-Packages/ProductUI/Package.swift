// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "ProductUI",
    products: [
        .library(name: "ProductUI", targets: ["ProductUI"]),
        .library(name: "ProductUIApple", targets: ["ProductUIApple"]),
    ],
    targets: [
        .target(
            name: "ProductUI"
        ),
        .target(
            name: "ProductUIApple",
            dependencies: ["ProductUI"]
        ),
        .testTarget(
            name: "ProductUITests",
            dependencies: ["ProductUI"]
        ),
    ]
)
