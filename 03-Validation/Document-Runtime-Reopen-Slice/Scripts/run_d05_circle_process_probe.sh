#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_ROOT="${TMPDIR:-/private/tmp}/emathica-d05-circle-state"
CACHE_ROOT="${TMPDIR:-/private/tmp}/emathica-d05-circle-state-cache"
mkdir -p "$BUILD_ROOT" "$CACHE_ROOT"
CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/modulecache" \
SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_ROOT/modulecache" \
swift build -c release -debug-info-format none --disable-sandbox \
  --product GeometryAdmissionProbe --package-path "$ROOT" \
  --scratch-path "$BUILD_ROOT" --cache-path "$CACHE_ROOT"

PROBE="$BUILD_ROOT/out/Products/Release/GeometryAdmissionProbe"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/emathica-d05-circle.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

regular_archive="$WORK/circle-regular-to-degenerate.emathica"
"$PROBE" seed-circle-state regular "$regular_archive"
"$PROBE" verify-circle-state regular "$regular_archive"
"$PROBE" move-circle-degenerate "$regular_archive"
# A fresh process decodes the edited archive and recomputes the semantic state.
"$PROBE" verify-circle-state degenerate "$regular_archive"

missing_archive="$WORK/circle-missing-reference.emathica"
"$PROBE" seed-circle-state missing "$missing_archive"
"$PROBE" verify-circle-state missing "$missing_archive"

printf '%s\n' 'D05 circle semantic state publication and independent reopen probe passed.'
