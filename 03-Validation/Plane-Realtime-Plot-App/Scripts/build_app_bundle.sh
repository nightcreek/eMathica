#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_PACKAGE="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="${PLANE_PLOT_BUILD_DIR:-${TMPDIR:-/tmp}/emathica-realtime-plot-app}"
APP_BUNDLE="${PLANE_PLOT_APP_BUNDLE:-${TMPDIR:-/tmp}/PlaneRealtimePlotApp.app}"
BUNDLE_ID="com.emathica.validation.realtimeplot"
EXECUTABLE="PlaneRealtimePlotApp"

SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-${TMPDIR:-/tmp}/emathica-manifest-module-cache}" \
    swift build --disable-sandbox --package-path "$APP_PACKAGE" --scratch-path "$BUILD_DIR"

BIN_DIR="$(swift build --show-bin-path --package-path "$APP_PACKAGE" --scratch-path "$BUILD_DIR")"
BIN_PATH="$BIN_DIR/$EXECUTABLE"
if [[ ! -f "$BIN_PATH" || ! -x "$BIN_PATH" ]]; then
    echo "SwiftPM executable missing or not executable: $BIN_PATH" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"
chmod 755 "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE"
cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Plane Realtime Plot Validation</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

# Sign only after the complete bundle (including Info.plist) has been assembled.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"
plutil -lint "$APP_BUNDLE/Contents/Info.plist"
echo "Built validation app: $APP_BUNDLE"
