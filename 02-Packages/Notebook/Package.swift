// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Notebook",
    products: [
        .library(name: "Notebook", targets: ["Notebook"]),
    ],
    dependencies: [
        .package(path: "../Document"),
        .package(path: "../Formula"),
    ],
    targets: [
        .target(
            name: "NotebookFileCoordination",
            path: "Sources/NotebookFileCoordination",
            publicHeadersPath: "include"
        ),
        .target(
            name: "NotebookFileCoordinationTestSupport",
            dependencies: ["NotebookFileCoordination"],
            path: "Tests/NotebookFileCoordinationTestSupport",
            publicHeadersPath: "include"
        ),
        .target(
            name: "Notebook",
            dependencies: [
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "Formula", package: "Formula"),
                "NotebookFileCoordination",
            ]
        ),
        .testTarget(
            name: "NotebookTests",
            dependencies: [
                "Notebook",
                "NotebookFileCoordination",
                "NotebookFileCoordinationTestSupport",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "Formula", package: "Formula"),
            ]
        ),
    ]
)
