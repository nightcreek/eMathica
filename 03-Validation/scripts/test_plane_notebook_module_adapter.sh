#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/plane-notebook-adapter-tests.XXXXXX")
app_sources="AudioNotebookBackendComposition.swift AudioNotebookLibraryFileStore.swift AudioNotebookModuleAdapter.swift AudioNotebookPersistenceCoordinator.swift NotebookMediaFileStore.swift NotebookMediaLinkFileStore.swift NotebookWorkspaceEditingSession.swift NotebookEmbeddedPageSession.swift NotebookEmbeddedRevisionSession.swift PlaneNotebookFunctionFileStore.swift PlaneNotebookModuleAdapter.swift PlaneNotebookPersistenceCoordinator.swift"

mkdir -p "$probe_dir/Sources/eMathica" "$probe_dir/Tests/eMathicaTests"
for source in $app_sources; do
    cp "$repo_root/eMathica/eMathica/$source" "$probe_dir/Sources/eMathica/$source"
    cmp "$repo_root/eMathica/eMathica/$source" "$probe_dir/Sources/eMathica/$source"
done
cp "$repo_root/eMathica/eMathicaTests/PlaneNotebookModuleAdapterTests.swift" \
   "$probe_dir/Tests/eMathicaTests/PlaneNotebookModuleAdapterTests.swift"
cmp "$repo_root/eMathica/eMathicaTests/PlaneNotebookModuleAdapterTests.swift" \
    "$probe_dir/Tests/eMathicaTests/PlaneNotebookModuleAdapterTests.swift"

cat > "$probe_dir/Package.swift" <<EOF
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlaneNotebookAdapterProbe",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "AudioCreation", path: "$repo_root/02-Packages/AudioCreation"),
        .package(name: "AudioFeature", path: "$repo_root/02-Packages/AudioFeature"),
        .package(name: "AudioPlayback", path: "$repo_root/02-Packages/AudioPlayback"),
        .package(name: "Canvas", path: "$repo_root/02-Packages/Canvas"),
        .package(name: "Document", path: "$repo_root/02-Packages/Document"),
        .package(name: "Formula", path: "$repo_root/02-Packages/Formula"),
        .package(name: "FunctionDefinitions", path: "$repo_root/02-Packages/FunctionDefinitions"),
        .package(name: "MathSemantics", path: "$repo_root/02-Packages/MathSemantics"),
        .package(name: "Notebook", path: "$repo_root/02-Packages/Notebook"),
        .package(name: "PlaneFeature", path: "$repo_root/02-Packages/PlaneFeature"),
        .package(name: "Sampling", path: "$repo_root/02-Packages/Sampling"),
    ],
    targets: [
        .target(name: "eMathica", dependencies: [
            .product(name: "AudioCreation", package: "AudioCreation"),
            .product(name: "AudioFeature", package: "AudioFeature"),
            .product(name: "AudioPlayback", package: "AudioPlayback"),
            .product(name: "DocumentModel", package: "Document"),
            .product(name: "DocumentRuntime", package: "Document"),
            .product(name: "Formula", package: "Formula"),
            .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "Notebook", package: "Notebook"),
            .product(name: "PlaneFeature", package: "PlaneFeature"),
            .product(name: "Sampling", package: "Sampling"),
        ], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "eMathicaTests", dependencies: [
            "eMathica",
            .product(name: "AudioCreation", package: "AudioCreation"),
            .product(name: "CanvasCore", package: "Canvas"),
            .product(name: "DocumentModel", package: "Document"),
            .product(name: "DocumentRuntime", package: "Document"),
            .product(name: "Formula", package: "Formula"),
            .product(name: "FunctionDefinitions", package: "FunctionDefinitions"),
            .product(name: "MathSemantics", package: "MathSemantics"),
            .product(name: "Notebook", package: "Notebook"),
            .product(name: "PlaneFeature", package: "PlaneFeature"),
            .product(name: "Sampling", package: "Sampling"),
        ]),
    ]
)
EOF

swift test --package-path "$probe_dir" "$@"
