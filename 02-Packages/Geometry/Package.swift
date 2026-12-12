// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Geometry",
    products: [
        .library(name: "Geometry", targets: ["Geometry"]),
        .library(name: "GeometryPersistence", targets: ["GeometryPersistence"]),
    ],
    dependencies: [
        .package(path: "../MathSemantics"),
        .package(path: "../Document"),
        .package(path: "../Persistence"),
    ],
    targets: [
        .target(name: "Geometry", dependencies: [.product(name: "MathSemantics", package: "MathSemantics")]),
        .target(name: "GeometryPersistence", dependencies: [
            "Geometry",
            .product(name: "DocumentModel", package: "Document"),
            .product(name: "DocumentRuntime", package: "Document"),
            .product(name: "Persistence", package: "Persistence"),
        ]),
        .testTarget(name: "GeometryTests", dependencies: ["Geometry", .product(name: "MathSemantics", package: "MathSemantics")]),
        .testTarget(name: "GeometryPersistenceTests", dependencies: [
            "GeometryPersistence", "Geometry", "Persistence",
            .product(name: "DocumentModel", package: "Document"),
            .product(name: "DocumentRuntime", package: "Document"),
            .product(name: "MathSemantics", package: "MathSemantics"),
        ]),
    ]
)
