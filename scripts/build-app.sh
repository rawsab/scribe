#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
swift build --configuration "$configuration" --arch arm64
binary_dir="$(swift build --configuration "$configuration" --arch arm64 --show-bin-path)"
app="$PWD/.build/Scribe.app"
mkdir -p "$app/Contents/MacOS"
cp "$binary_dir/Scribe" "$app/Contents/MacOS/Scribe"
cp scripts/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
