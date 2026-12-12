// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "NotebookUI",
    products: [
        .library(name: "NotebookUI", targets: ["NotebookUI"]),
    ],
    dependencies: [
        .package(path: "../Notebook"),
        .package(path: "../FormulaUI"),
        .package(path: "../Document"),
        .package(path: "../Formula"),
        .package(path: "../MathSemantics"),
    ],
    targets: [
        .target(
            name: "NotebookUI",
            dependencies: [
                .product(name: "Notebook", package: "Notebook"),
                .product(name: "FormulaUI", package: "FormulaUI"),
            ]
        ),
        .testTarget(
            name: "NotebookUITests",
            dependencies: [
                "NotebookUI",
                .product(name: "Notebook", package: "Notebook"),
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "DocumentRuntime", package: "Document"),
                .product(name: "Formula", package: "Formula"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "MathSemantics", package: "MathSemantics"),
            ]
        ),
    ]
)
