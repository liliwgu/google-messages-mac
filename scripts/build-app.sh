#!/usr/bin/env bash
# Builds "Messages for Web.app" into ./build using only the Xcode Command Line Tools.
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Messages for Web"
APP="build/${APP_NAME}.app"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/GoogleMessages"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GoogleMessages"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Sign with the sandbox entitlements and the hardened runtime.
# SIGN_IDENTITY defaults to "-" (ad-hoc), which is enough for your own Mac.
codesign --force --options runtime \
  --entitlements Resources/GoogleMessages.entitlements \
  --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
echo "To install: cp -R \"$APP\" /Applications/"
