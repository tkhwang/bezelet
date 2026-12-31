#!/bin/bash
# Builds dist/Bezelet.app. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Bezelet
app=dist/Bezelet.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Bezelet" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
echo "$app"
