#!/bin/bash
set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage: scripts/dev/run-main-app.sh [Debug|Release] [--build-only]

Builds the clean local main worktree with an SHA/config-specific DerivedData path.
By default, opens that exact App bundle. --build-only skips launch.
EOF
}

CONFIGURATION="${1:-Debug}"
ACTION="${2:---launch}"
if [[ "$CONFIGURATION" != "Debug" && "$CONFIGURATION" != "Release" ]]; then
    usage
    exit 2
fi
if [[ "$ACTION" != "--launch" && "$ACTION" != "--build-only" ]]; then
    usage
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR/../.." rev-parse --show-toplevel)"
BRANCH="$(git -C "$REPO_ROOT" branch --show-current)"
if [[ "$BRANCH" != "main" ]]; then
    echo "Refusing to launch: expected branch main, found '$BRANCH' at $REPO_ROOT" >&2
    exit 3
fi
if [[ -n "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=all)" ]]; then
    echo "Refusing to launch: main worktree is not clean: $REPO_ROOT" >&2
    git -C "$REPO_ROOT" status --short >&2
    exit 4
fi

GIT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD)"
SHORT_SHA="${GIT_SHA:0:12}"
DERIVED_DATA_PATH="${HOME}/Library/Developer/Xcode/DerivedData/eMathica-main-${SHORT_SHA}-${CONFIGURATION}"
APP_BUNDLE="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION/eMathica.app"
APP_EXECUTABLE="$APP_BUNDLE/Contents/MacOS/eMathica"
BUNDLE_ID="eMathica.eMathica"
DISPLAY_NAME="eMathica-main-$CONFIGURATION"

echo "Building eMathica from $REPO_ROOT"
echo "  branch: $BRANCH"
echo "  git SHA: $GIT_SHA"
echo "  configuration: $CONFIGURATION"
echo "  scheme/target: eMathica / eMathica"
echo "  DerivedData: $DERIVED_DATA_PATH"

xcodebuild build \
    -quiet \
    -project "$REPO_ROOT/eMathica/eMathica.xcodeproj" \
    -scheme eMathica \
    -configuration "$CONFIGURATION" \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    CODE_SIGNING_ALLOWED=NO

if [[ ! -x "$APP_EXECUTABLE" ]]; then
    echo "Build succeeded but executable is missing: $APP_EXECUTABLE" >&2
    exit 5
fi

python3 - "$APP_BUNDLE/Contents/Info.plist" "$GIT_SHA" "$BRANCH" "$CONFIGURATION" "$REPO_ROOT" "$DERIVED_DATA_PATH" "$DISPLAY_NAME" <<'PY'
import plistlib
import sys

(plist_path, git_sha, branch, configuration, source_path,
 derived_data_path, display_name) = sys.argv[1:]
with open(plist_path, "rb") as stream:
    info = plistlib.load(stream)
info["CFBundleDisplayName"] = display_name
info["EMathicaBuildGitSHA"] = git_sha
info["EMathicaBuildBranch"] = branch
info["EMathicaBuildConfiguration"] = configuration
info["EMathicaBuildSourcePath"] = source_path
info["EMathicaBuildDerivedDataPath"] = derived_data_path
with open(plist_path, "wb") as stream:
    plistlib.dump(info, stream, sort_keys=True)
PY

EXECUTABLE_SHA256="$(shasum -a 256 "$APP_EXECUTABLE" | awk '{print $1}')"
IDENTITY_FILE="$DERIVED_DATA_PATH/eMathica-build-identity.txt"
cat >"$IDENTITY_FILE" <<EOF
source_path=$REPO_ROOT
branch=$BRANCH
git_sha=$GIT_SHA
configuration=$CONFIGURATION
scheme=eMathica
target=eMathica
bundle_id=$BUNDLE_ID
bundle_path=$APP_BUNDLE
executable_path=$APP_EXECUTABLE
executable_sha256=$EXECUTABLE_SHA256
EOF

echo "Built App identity:"
cat "$IDENTITY_FILE"
echo "Info.plist identity values:"
/usr/libexec/PlistBuddy -c 'Print :EMathicaBuildGitSHA' "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :EMathicaBuildBranch' "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :EMathicaBuildConfiguration' "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :EMathicaBuildSourcePath' "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP_BUNDLE/Contents/Info.plist"

if [[ "$ACTION" == "--build-only" ]]; then
    echo "Build-only requested; no App process was launched."
    exit 0
fi

matching_pid=""
other_instances=()
while IFS= read -r pid; do
    [[ -n "$pid" ]] || continue
    executable_path="$(lsof -a -p "$pid" -d txt -Fn 2>/dev/null | sed -n 's/^n//p' | head -1 || true)"
    [[ -n "$executable_path" ]] || continue
    if [[ "$executable_path" == "$APP_EXECUTABLE" ]]; then
        matching_pid="$pid"
    else
        other_instances+=("$pid $executable_path")
    fi
done < <(pgrep -x eMathica 2>/dev/null || true)

for instance in "${other_instances[@]}"; do
    echo "Other eMathica instance left running: $instance" >&2
done

if [[ -n "$matching_pid" ]]; then
    echo "Activating existing instance PID $matching_pid from this exact bundle path."
    open -a "$APP_BUNDLE"
    launched_pid="$matching_pid"
else
    echo "Launching explicit bundle path: $APP_BUNDLE"
    open -n "$APP_BUNDLE"
    launched_pid=""
    for _ in {1..40}; do
        while IFS= read -r pid; do
            [[ -n "$pid" ]] || continue
            executable_path="$(lsof -a -p "$pid" -d txt -Fn 2>/dev/null | sed -n 's/^n//p' | head -1 || true)"
            if [[ "$executable_path" == "$APP_EXECUTABLE" ]]; then
                launched_pid="$pid"
                break
            fi
        done < <(pgrep -x eMathica 2>/dev/null || true)
        [[ -n "$launched_pid" ]] && break
        sleep 0.25
    done
    if [[ -z "$launched_pid" ]]; then
        echo "LaunchServices accepted the request, but no process matched $APP_EXECUTABLE" >&2
        exit 6
    fi
fi

echo "Running expected executable as PID $launched_pid: $APP_EXECUTABLE"
