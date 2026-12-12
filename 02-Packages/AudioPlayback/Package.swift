// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AudioPlayback",
    platforms: [
        .macOS(.v12),
        .iOS(.v15),
    ],
    products: [
        .library(name: "AudioPlayback", targets: ["AudioPlayback"]),
    ],
    targets: [
        .target(name: "AudioPlayback"),
        .testTarget(name: "AudioPlaybackTests", dependencies: ["AudioPlayback"]),
    ]
)
