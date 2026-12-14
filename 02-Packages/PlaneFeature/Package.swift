// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PlaneFeature",
    products: [
        .library(name: "PlaneFeature", targets: ["PlaneFeature"]),
        .library(name: "PlaneFeatureApple", targets: ["PlaneFeatureApple"]),
    ],
    dependencies: [
        .package(path: "../Document"),
        .package(path: "../Geometry"),
        .package(path: "../Persistence"),
        .package(path: "../Canvas"),
        .package(path: "../Formula"),
        .package(path: "../FormulaUI"),
        .package(path: "../FunctionDefinitions"),
        .package(path: "../MathSemantics"),
        .package(path: "../MathKeyboard"),
        .package(path: "../NumericalComputation"),
        .package(path: "../ProductUI"),
        .package(path: "../Sampling"),
        .package(path: "../SymbolicComputation"),
    ],
    targets: [
        .target(name: "PlaneRegionLab", dependencies: [
            .product(name: "Geometry", package: "Geometry"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "SymbolicComputation", package: "SymbolicComputation"),
            .product(name: "CanvasApple", package: "Canvas", condition: .when(platforms: [.macOS])),
        ]),
        .testTarget(name: "PlaneRegionLabTests", dependencies: [
            "PlaneRegionLab",
            .product(name: "Geometry", package: "Geometry"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "CanvasApple", package: "Canvas", condition: .when(platforms: [.macOS])),
        ]),
        .target(
            name: "PlaneFeature",
            dependencies: [
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "GeometryPersistence", package: "Geometry"),
                .product(name: "Persistence", package: "Persistence"),
                .product(name: "Formula", package: "Formula"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "ProductUI", package: "ProductUI"),
                .product(name: "ProductUIApple", package: "ProductUI"),
                .product(name: "Sampling", package: "Sampling"),
                .product(name: "CanvasCore", package: "Canvas"),
            ]
        ),
        .target(
            name: "PlaneFeatureApple",
            dependencies: [
                "PlaneFeature",
                "PlaneRegionLab",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "CanvasApple", package: "Canvas"),
                .product(name: "CanvasCore", package: "Canvas"),
                .product(name: "FormulaUIApple", package: "FormulaUI"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "MathKeyboard", package: "MathKeyboard"),
                .product(name: "MathKeyboardApple", package: "MathKeyboard"),
                .product(name: "Formula", package: "Formula"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "ProductUI", package: "ProductUI"),
                .product(name: "ProductUIApple", package: "ProductUI"),
                .product(name: "Sampling", package: "Sampling"),
            ]
        ),
        .testTarget(
            name: "PlaneFeatureTests",
            dependencies: [
                "PlaneFeature",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "GeometryPersistence", package: "Geometry"),
                .product(name: "Persistence", package: "Persistence"),
                .product(name: "Formula", package: "Formula"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
                .product(name: "MathSemantics", package: "MathSemantics"),
                .product(name: "NumericalComputation", package: "NumericalComputation"),
                .product(name: "ProductUI", package: "ProductUI"),
                .product(name: "ProductUIApple", package: "ProductUI"),
                .product(name: "Sampling", package: "Sampling"),
                .product(name: "CanvasCore", package: "Canvas"),
                .product(name: "MathKeyboard", package: "MathKeyboard"),
            ]
        ),
        .testTarget(
            name: "PlaneFeatureAppleTests",
            dependencies: [
                "PlaneFeatureApple",
                "PlaneFeature",
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "Geometry", package: "Geometry"),
                .product(name: "GeometryPersistence", package: "Geometry"),
                .product(name: "CanvasCore", package: "Canvas"),
            ]
        ),
    ]
)
