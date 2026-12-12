// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PluginSystem",
    products: [
        .library(name: "PluginSystem", targets: ["PluginSystem"]),
        .library(name: "PluginSystemWire", targets: ["PluginSystemWire"]),
        .library(name: "PluginSystemTransport", targets: ["PluginSystemTransport"]),
        .library(name: "PluginSystemWorkflow", targets: ["PluginSystemWorkflow"]),
        .library(name: "PluginSystemPackage", targets: ["PluginSystemPackage"]),
        .library(name: "PluginSystemGitHub", targets: ["PluginSystemGitHub"]),
        .library(name: "PluginSystemPackageTrust", targets: ["PluginSystemPackageTrust"]),
        .library(name: "PluginSystemPackageStore", targets: ["PluginSystemPackageStore"]),
        .library(name: "PluginSystemPackageRuntime", targets: ["PluginSystemPackageRuntime"]),
        .library(name: "PluginSystemMacOS", targets: ["PluginSystemMacOS"]),
        .executable(name: "emplugin", targets: ["PluginPackageTool"]),
    ],
    targets: [
        .target(name: "PluginSystem"),
        .target(name: "PluginSystemWire"),
        .target(name: "PluginSystemTransport", dependencies: ["PluginSystem", "PluginSystemWire"]),
        .target(
            name: "PluginSystemWorkflow",
            dependencies: ["PluginSystem", "PluginSystemWire", "PluginSystemTransport"]
        ),
        .target(
            name: "PluginSystemPackage",
            dependencies: ["PluginSystemWorkflow", "PluginSystemWire"]
        ),
        .target(name: "PluginSystemGitHub", dependencies: ["PluginSystemPackage"]),
        .target(
            name: "PluginSystemPackageTrust",
            dependencies: ["PluginSystemPackage", "PluginSystemGitHub"]
        ),
        .target(
            name: "PluginSystemPackageStore",
            dependencies: ["PluginSystemPackage", "PluginSystemGitHub", "PluginSystemPackageTrust"]
        ),
        .target(
            name: "PluginSystemPackageRuntime",
            dependencies: [
                "PluginSystem",
                "PluginSystemWire",
                "PluginSystemTransport",
                "PluginSystemWorkflow",
                "PluginSystemPackage",
                "PluginSystemPackageTrust",
                "PluginSystemPackageStore"
            ]
        ),
        .executableTarget(
            name: "PluginPackageTool",
            dependencies: ["PluginSystemPackage", "PluginSystemWorkflow"]
        ),
        .target(
            name: "PluginSystemMacOS",
            dependencies: [
                "PluginSystem",
                "PluginSystemWire",
                "PluginSystemTransport",
                "PluginSystemPackage",
                "PluginSystemGitHub",
                "PluginSystemPackageTrust",
                "PluginSystemPackageStore"
            ]
        ),
        .testTarget(name: "PluginSystemTests", dependencies: ["PluginSystem"]),
        .testTarget(name: "PluginSystemWireTests", dependencies: ["PluginSystemWire"]),
        .testTarget(
            name: "PluginSystemTransportTests",
            dependencies: ["PluginSystemTransport", "PluginSystem", "PluginSystemWire"]
        ),
        .testTarget(
            name: "PluginSystemWorkflowTests",
            dependencies: ["PluginSystemWorkflow", "PluginSystemTransport", "PluginSystemWire", "PluginSystem"]
        ),
        .testTarget(
            name: "PluginSystemPackageTests",
            dependencies: ["PluginSystemPackage", "PluginSystemWorkflow", "PluginSystemWire"]
        ),
        .testTarget(
            name: "PluginSystemGitHubTests",
            dependencies: ["PluginSystemGitHub", "PluginSystemPackage", "PluginSystemWorkflow", "PluginSystemWire"]
        ),
        .testTarget(
            name: "PluginSystemPackageTrustTests",
            dependencies: ["PluginSystemPackageTrust", "PluginSystemPackage", "PluginSystemGitHub"]
        ),
        .testTarget(
            name: "PluginSystemPackageStoreTests",
            dependencies: ["PluginSystemPackageStore", "PluginSystemPackageTrust", "PluginSystemPackage", "PluginSystemGitHub", "PluginSystemWorkflow", "PluginSystemWire"],
            resources: [.copy("Fixtures/PlaneSamplingInspection.emugin")]
        ),
        .testTarget(
            name: "PluginSystemPackageRuntimeTests",
            dependencies: [
                "PluginSystemPackageRuntime",
                "PluginSystemPackageStore",
                "PluginSystemPackageTrust",
                "PluginSystemPackage",
                "PluginSystemWorkflow",
                "PluginSystemTransport",
                "PluginSystemWire",
                "PluginSystem"
            ]
        ),
        .testTarget(
            name: "PluginSystemMacOSTests",
            dependencies: ["PluginSystemMacOS", "PluginSystemPackage"]
        ),
    ]
)
