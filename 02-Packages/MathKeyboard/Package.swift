// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MathKeyboard",
    platforms: [.macOS(.v12), .iOS(.v16)],
    products: [
        .library(name: "MathKeyboard", targets: ["MathKeyboard"]),
        .library(name: "MathKeyboardApple", targets: ["MathKeyboardApple"]),
    ],
    dependencies: [
        .package(path: "../Formula"),
        .package(path: "../FormulaUI"),
    ],
    targets: [
        .target(
            name: "MathKeyboard",
            dependencies: [.product(name: "FormulaUI", package: "FormulaUI")]
        ),
        .target(
            name: "MathKeyboardApple",
            dependencies: [
                "MathKeyboard",
                .product(name: "Formula", package: "Formula"),
                .product(name: "FormulaUI", package: "FormulaUI"),
                .product(name: "FormulaUIApple", package: "FormulaUI"),
            ]
        ),
        .testTarget(name: "MathKeyboardTests", dependencies: ["MathKeyboard"]),
    ]
)
