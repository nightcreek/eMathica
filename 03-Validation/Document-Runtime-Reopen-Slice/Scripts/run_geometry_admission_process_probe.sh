#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_ROOT="${TMPDIR:-/private/tmp}/emathica-d04-geometry-admission"
CACHE_ROOT="${TMPDIR:-/private/tmp}/emathica-d04-geometry-admission-cache"
mkdir -p "$BUILD_ROOT" "$CACHE_ROOT"
CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/modulecache" \
SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_ROOT/modulecache" \
swift build -c release -debug-info-format none --disable-sandbox \
  --product GeometryAdmissionProbe --package-path "$ROOT" \
  --scratch-path "$BUILD_ROOT" --cache-path "$CACHE_ROOT"

PROBE="$BUILD_ROOT/out/Products/Release/GeometryAdmissionProbe"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/emathica-d04-geometry.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ARCHIVE="$WORK/geometry-with-opaque.emathica"
UNKNOWN_ARCHIVE="$WORK/geometry-with-unknown-control-metadata.emathica"

"$PROBE" seed "$ARCHIVE"
"$PROBE" edit-resave "$ARCHIVE"
"$PROBE" verify "$ARCHIVE"
"$PROBE" seed-unknown "$UNKNOWN_ARCHIVE"
"$PROBE" refuse-unknown-edit "$UNKNOWN_ARCHIVE"
"$PROBE" verify-unknown "$UNKNOWN_ARCHIVE"
printf '%s\n' 'D04 Geometry typed+opaque durable admission/reopen probe passed.'
