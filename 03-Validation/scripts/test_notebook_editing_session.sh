#!/bin/sh
set -eu
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/notebook-editing-session-tests.XXXXXX")
mkdir -p "$probe_dir/Sources/eMathica" "$probe_dir/Tests/eMathicaTests"
source_name=NotebookWorkspaceEditingSession.swift
test_names="NotebookWorkspaceEditingSessionTests.swift NotebookFormulaRenderingTests.swift"
cp "$repo_root/eMathica/eMathica/$source_name" "$probe_dir/Sources/eMathica/$source_name"
for test_name in $test_names; do
    cp "$repo_root/eMathica/eMathicaTests/$test_name" "$probe_dir/Tests/eMathicaTests/$test_name"
    cmp "$repo_root/eMathica/eMathicaTests/$test_name" "$probe_dir/Tests/eMathicaTests/$test_name"
done
integration_source="$repo_root/03-Validation/fixtures/notebook/PlaneFormulaToNotebookTests.swift"
cp "$integration_source" "$probe_dir/Tests/eMathicaTests/PlaneFormulaToNotebookTests.swift"
cmp "$integration_source" "$probe_dir/Tests/eMathicaTests/PlaneFormulaToNotebookTests.swift"
cat > "$probe_dir/Package.swift" <<MANIFEST
// swift-tools-version: 6.2
import PackageDescription
let deps: [Target.Dependency] = [
    .product(name: "Notebook", package: "Notebook"),
    .product(name: "Formula", package: "Formula"),
    .product(name: "DocumentModel", package: "Document"),
    .product(name: "DocumentRuntime", package: "Document"),
]
let package = Package(
    name: "NotebookEditingSessionProbe", platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Notebook", path: "$repo_root/02-Packages/Notebook"),
        .package(name: "PlaneFeature", path: "$repo_root/02-Packages/PlaneFeature"),
        .package(name: "MathKeyboard", path: "$repo_root/02-Packages/MathKeyboard"),
        .package(name: "FormulaUI", path: "$repo_root/02-Packages/FormulaUI"),
        .package(name: "Formula", path: "$repo_root/02-Packages/Formula"),
        .package(name: "Document", path: "$repo_root/02-Packages/Document"),
    ],
    targets: [
        .target(name: "eMathica", dependencies: deps, swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "eMathicaTests", dependencies: ["eMathica"] + deps + [
                    .product(name: "PlaneFeatureApple", package: "PlaneFeature"),
                    .product(name: "MathKeyboard", package: "MathKeyboard"),
                    .product(name: "FormulaUI", package: "FormulaUI"),
                    .product(name: "FormulaUIApple", package: "FormulaUI"),
                    ],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
MANIFEST
cmp "$repo_root/eMathica/eMathica/$source_name" "$probe_dir/Sources/eMathica/$source_name"
swift test --package-path "$probe_dir" "$@"
