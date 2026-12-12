#!/bin/bash
set -euo pipefail

if [[ "$#" -ne 2 ]]; then
    echo "Usage: $0 <derived-data-path> <simulator-udid>" >&2
    exit 64
fi

derived_data_path="$1"
simulator_id="$2"
host_app="$derived_data_path/Build/Products/Debug-iphonesimulator/eMathicaPadPluginHost.app"
fixture_package="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/PluginImportUITest.emugin"
provider_bundle_id="org.emathica.tests.PluginSourceFixture"

if [[ ! -d "$host_app" ]]; then
    echo "Build the eMathicaPadPluginHost Debug simulator app first: $host_app" >&2
    exit 66
fi
if [[ ! -f "$fixture_package" ]]; then
    echo "Missing UI-test package fixture: $fixture_package" >&2
    exit 66
fi

simulator_row="$(xcrun simctl list devices | awk -v identifier="$simulator_id" 'index($0, identifier) { print; exit }')"
if [[ -z "$simulator_row" ]]; then
    echo "Unknown simulator: $simulator_id" >&2
    exit 69
fi
if [[ "$simulator_row" != *"(Booted)"* ]]; then
    xcrun simctl boot "$simulator_id"
    xcrun simctl bootstatus "$simulator_id" -b
fi

fixture_root="$(mktemp -d /private/tmp/emathica-plugin-source-fixture.XXXXXX)"
provider_app="$fixture_root/PluginSourceFixture.app"
ditto "$host_app" "$provider_app"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleIdentifier $provider_bundle_id" \
    -c 'Set :CFBundleName PluginSourceFixture' \
    -c 'Add :CFBundleDisplayName string PluginSourceFixture' \
    "$provider_app/Info.plist"
codesign --force --deep --sign - "$provider_app"
xcrun simctl install "$simulator_id" "$provider_app"

provider_container="$(xcrun simctl get_app_container "$simulator_id" "$provider_bundle_id" data)"
mkdir -p "$provider_container/Documents"
cp "$fixture_package" "$provider_container/Documents/PluginSourceFixture.emugin"

echo "Installed temporary Files provider: $provider_bundle_id"
echo "Temporary app copy: $provider_app"
echo "Seeded package: $provider_container/Documents/PluginSourceFixture.emugin"
