// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "SpaceFeature",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SpaceFeature", targets: ["SpaceFeature"]),
        .library(name: "SpaceFeatureApple", targets: ["SpaceFeatureApple"]),
    ],
    dependencies: [
        .package(path: "../Formula"),
        .package(path: "../MathSemantics"),
        .package(path: "../NumericalComputation"),
        .package(path: "../Sampling"),
        .package(path: "../FormulaUI"),
        .package(path: "../MathKeyboard"),
        .package(path: "../Geometry"),
        .package(path: "../Document"),
        .package(path: "../Persistence"),
        .package(path: "../ProductUI"),
        .package(path: "../Canvas"),
    ],
    targets: [
        .target(
            name: "SpaceFeature",
            dependencies: [
                .product(name: "Formula", package: "Formula"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "Sampling", package: "Sampling"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "CanvasCore", package: "Canvas"),
            ]
        ),
        .target(
            name: "SpaceFeatureApple",
            dependencies: [
                "SpaceFeature",
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "FormulaUIApple", package: "FormulaUI"),
                .product(name: "MathKeyboard", package: "MathKeyboard"),
                .product(name: "MathKeyboardApple", package: "MathKeyboard"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "GeometryPersistence", package: "Geometry"),
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "ProductUI", package: "ProductUI"),
                .product(name: "ProductUIApple", package: "ProductUI"),
                .product(name: "CanvasCore", package: "Canvas"),
                .product(name: "CanvasApple", package: "Canvas"),
            ]
        ),
        .testTarget(
            name: "SpaceFeatureTests",
            dependencies: [
                "SpaceFeature",
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "Formula", package: "Formula"),
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
        .testTarget(
            name: "SpaceFeatureAppleTests",
            dependencies: [
                "SpaceFeatureApple",
                "SpaceFeature",
                .product(name: "Formula", package: "Formula"),
                .product(name: "MathKeyboard", package: "MathKeyboard"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "Persistence", package: "Persistence"),
                .product(name: "PersistenceFileSystem", package: "Persistence"),
                .product(name: "CanvasCore", package: "Canvas"),
            ]
        ),
    ]
)
