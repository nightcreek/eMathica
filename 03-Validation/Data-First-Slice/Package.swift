// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DataFirstSliceValidation",
    products: [.executable(name: "DataAnalysisDemo", targets: ["DataAnalysisDemo"])],
    dependencies: [
        .package(path: "../../02-Packages/DataAnalysis"),
        .package(path: "../../02-Packages/Document"),
        .package(path: "../../02-Packages/Persistence"),
    ],
    targets: [
        .executableTarget(
            name: "DataAnalysisDemo",
            dependencies: [
                .product(name: "DataAnalysis", package: "DataAnalysis"),
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "Persistence", package: "Persistence"),
            ]
        ),
        .testTarget(
            name: "DataAnalysisPersistenceIntegrationTests",
            dependencies: [
                .product(name: "DataAnalysis", package: "DataAnalysis"),
                .product(name: "DocumentModel", package: "Document"),
                .product(name: "Persistence", package: "Persistence"),
            ]
        ),
    ]
)
