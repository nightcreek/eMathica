// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Canvas",
    products: [
        .library(name: "CanvasCore", targets: ["CanvasCore"]),
        .library(name: "CanvasApple", targets: ["CanvasApple"]),
    ],
    targets: [
        .target(name: "CanvasCore"),
        .target(name: "CanvasApple", dependencies: ["CanvasCore"]),
        .testTarget(name: "CanvasCoreTests", dependencies: ["CanvasCore"]),
        .testTarget(name: "CanvasAppleTests", dependencies: ["CanvasApple", "CanvasCore"]),
    ]
)
