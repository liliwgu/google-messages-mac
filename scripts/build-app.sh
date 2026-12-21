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
# Version numbers. The updater installs a build only if its CFBundleVersion is higher than
# the installed one, so CI passes the run number here. Local builds keep the plist's values.
if [ -n "${APP_BUILD:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${APP_BUILD}" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 0.1.${APP_BUILD}" "$APP/Contents/Info.plist"
fi

# Sparkle (automatic updates). Copy the framework SwiftPM downloaded (checksum-pinned) into the app.
SPARKLE_SRC="$(find .build/artifacts -type d -name Sparkle.framework -path '*macos*' | head -1)"
[ -d "$SPARKLE_SRC" ] || { echo "Sparkle.framework not found under .build/artifacts"; exit 1; }
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE_SRC" "$APP/Contents/Frameworks/Sparkle.framework"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# The app downloads updates itself (it already has network access), so Sparkle's separate
# downloader service isn't needed. Removing it leaves less code in the app.
rm -rf "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
# App icon: turn the 1024px PNG into an .icns with Apple's built-in tools.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size*2)) $((size*2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Sign with the sandbox entitlements and the hardened runtime.
# SIGN_IDENTITY defaults to "-" (ad-hoc), which is enough for your own Mac. CI sets it to the
# app's own certificate (see scripts/make-signing-cert.sh), so every build is the same app to macOS.
# Sparkle's parts are signed first, inside out, as Sparkle's sandboxing guide describes.
ID="${SIGN_IDENTITY:--}"
# Apple's timestamp service only accepts Apple-issued certificates.
case "$ID" in "Developer ID"*) TS="--timestamp" ;; *) TS="--timestamp=none" ;; esac
codesign --force --options runtime "$TS" --sign "$ID" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
codesign --force --options runtime "$TS" --sign "$ID" "$SPARKLE/Versions/B/Autoupdate"
codesign --force --options runtime "$TS" --sign "$ID" "$SPARKLE/Versions/B/Updater.app"
codesign --force --options runtime "$TS" --sign "$ID" "$SPARKLE"
codesign --force --options runtime "$TS" \
  --entitlements Resources/GoogleMessages.entitlements \
  --sign "$ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
echo "To install: cp -R \"$APP\" /Applications/"
