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

# Ad-hoc signature: enough for running on your own Mac.
codesign --force --deep --sign - "$APP"

echo "Built: $APP"
echo "To install: cp -R \"$APP\" /Applications/"
