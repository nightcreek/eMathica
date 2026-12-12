#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/notebook-media-store-tests.XXXXXX")

mkdir -p "$probe_dir/Sources/eMathica" "$probe_dir/Tests/eMathicaTests"
cp "$repo_root/eMathica/eMathica/NotebookMediaFileStore.swift" \
   "$probe_dir/Sources/eMathica/NotebookMediaFileStore.swift"
cp "$repo_root/eMathica/eMathicaTests/NotebookMediaFileStoreTests.swift" \
   "$probe_dir/Tests/eMathicaTests/NotebookMediaFileStoreTests.swift"

cat > "$probe_dir/Package.swift" <<EOF
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotebookMediaStoreProbe",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Notebook", path: "$repo_root/02-Packages/Notebook"),
    ],
    targets: [
        .target(
            name: "eMathica",
            dependencies: [.product(name: "Notebook", package: "Notebook")]
        ),
        .testTarget(
            name: "eMathicaTests",
            dependencies: ["eMathica", .product(name: "Notebook", package: "Notebook")]
        ),
    ]
)
EOF

cmp "$repo_root/eMathica/eMathica/NotebookMediaFileStore.swift" \
    "$probe_dir/Sources/eMathica/NotebookMediaFileStore.swift"
cmp "$repo_root/eMathica/eMathicaTests/NotebookMediaFileStoreTests.swift" \
    "$probe_dir/Tests/eMathicaTests/NotebookMediaFileStoreTests.swift"

swift test --package-path "$probe_dir"
