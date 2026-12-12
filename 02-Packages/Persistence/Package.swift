// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Persistence",
    products: [
        .library(name: "Persistence", targets: ["Persistence"]),
        .library(name: "PersistenceFileSystem", targets: ["PersistenceFileSystem"]),
    ],
    dependencies: [.package(path: "../Document")],
    targets: [
        .target(name: "Persistence", dependencies: [.product(name: "DocumentModel", package: "Document")]),
        .target(
            name: "PersistenceFileSystem",
            dependencies: [
                "Persistence",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
            ]
        ),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", .product(name: "DocumentModel", package: "Document")]),
        .testTarget(
            name: "PersistenceFileSystemTests",
            dependencies: [
                "PersistenceFileSystem",
                "Persistence",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
            ]
        ),
    ]
)
