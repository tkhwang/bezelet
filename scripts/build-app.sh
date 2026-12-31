#!/bin/bash
# Builds dist/Bezelet.app. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc,
# and UNIVERSAL=1 to build for both Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."

build=(swift build -c release --product Bezelet)
if [ "${UNIVERSAL:-0}" = 1 ]; then build+=(--arch arm64 --arch x86_64); fi
sign=(codesign --force --options runtime --sign "${SIGN_IDENTITY:--}")
# Notarization requires a secure timestamp; an ad hoc signature cannot have one.
if [ -n "${SIGN_IDENTITY:-}" ]; then sign+=(--timestamp); fi

"${build[@]}"
app=dist/Bezelet.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$("${build[@]}" --show-bin-path)/Bezelet" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
"${sign[@]}" "$app"
echo "$app"
