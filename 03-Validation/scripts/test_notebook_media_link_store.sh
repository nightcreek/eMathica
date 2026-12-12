#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/notebook-media-link-tests.XXXXXX")

mkdir -p "$probe_dir/Sources/eMathica" "$probe_dir/Tests/eMathicaTests"
cp "$repo_root/eMathica/eMathica/NotebookMediaLinkFileStore.swift" \
   "$probe_dir/Sources/eMathica/NotebookMediaLinkFileStore.swift"
cp "$repo_root/eMathica/eMathicaTests/NotebookMediaLinkFileStoreTests.swift" \
   "$probe_dir/Tests/eMathicaTests/NotebookMediaLinkFileStoreTests.swift"

cat > "$probe_dir/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotebookMediaLinkProbe",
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

cmp "$repo_root/eMathica/eMathica/NotebookMediaLinkFileStore.swift" \
    "$probe_dir/Sources/eMathica/NotebookMediaLinkFileStore.swift"
cmp "$repo_root/eMathica/eMathicaTests/NotebookMediaLinkFileStoreTests.swift" \
    "$probe_dir/Tests/eMathicaTests/NotebookMediaLinkFileStoreTests.swift"

swift test --package-path "$probe_dir"
