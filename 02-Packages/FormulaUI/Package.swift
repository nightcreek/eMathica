// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FormulaUI",
    products: [
        .library(name: "FormulaUI", targets: ["FormulaUI"]),
        .library(name: "FormulaUIApple", targets: ["FormulaUIApple"]),
    ],
    dependencies: [
        .package(path: "../Formula"),
    ],
    targets: [
        .target(
            name: "FormulaUI",
            dependencies: [.product(name: "Formula", package: "Formula")]
        ),
        .target(
            name: "FormulaUIApple",
            dependencies: [
                "FormulaUI",
                .product(name: "Formula", package: "Formula"),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "FormulaUITests",
            dependencies: [
                "FormulaUI",
                .product(name: "Formula", package: "Formula"),
            ]
        ),
        .testTarget(
            name: "FormulaUIAppleTests",
            dependencies: [
                "FormulaUIApple",
                "FormulaUI",
                .product(name: "Formula", package: "Formula"),
            ]
        ),
    ]
)
