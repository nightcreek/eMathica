#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_ROOT="${TMPDIR:-/private/tmp}/emathica-d04-release"
CACHE_ROOT="${TMPDIR:-/private/tmp}/emathica-d04-cache"
mkdir -p "$BUILD_ROOT" "$CACHE_ROOT"
CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/modulecache" \
SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_ROOT/modulecache" \
swift build -c release -debug-info-format none --disable-sandbox \
  --product D04CompatibilityProbe --package-path "$ROOT" \
  --scratch-path "$BUILD_ROOT" --cache-path "$CACHE_ROOT"
PROBE="$BUILD_ROOT/out/Products/Release/D04CompatibilityProbe"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/emathica-d04.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FILE="$WORK/downgrade.emathica"
"$PROBE" seed-v2 "$FILE"
"$PROBE" v1-edit-resave "$FILE"
"$PROBE" verify-v2 "$FILE"

MIGRATION_FILE="$WORK/migration.emathica"
"$PROBE" seed-v1 "$MIGRATION_FILE"
"$PROBE" migrate-v1-v2 "$MIGRATION_FILE"
"$PROBE" verify-migrated-v2 "$MIGRATION_FILE"

printf '%s\n' 'D04 cross-process downgrade/resave and explicit migration probes passed.'
