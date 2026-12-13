#!/bin/bash
# Builds Cue.app into ./build
# Needs macOS 14+ and either Xcode or the Command Line Tools (xcode-select --install).
#   ./build.sh            build for this Mac
#   ./build.sh universal  build for both Apple silicon and Intel Macs (needs Xcode)
set -euo pipefail
cd "$(dirname "$0")"

ARCH_FLAGS=()
if [[ "${1:-}" == "universal" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "Building…"
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Cue.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Cue" "$APP/Contents/MacOS/Cue"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/Cue.icns "$APP/Contents/Resources/Cue.icns"

VERSION="${CUE_VERSION:-1.0.0}"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"

codesign --force --sign - "$APP"

echo "Built $APP"
echo "Open it with:  open $APP"
