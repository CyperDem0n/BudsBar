#!/bin/bash
# Builds BudsBar.app next to this script. Needs macOS 15 or later and Apple's command line tools.
#   ./build.sh            build
#   ./build.sh install    build, copy to /Applications and open
#   ./build.sh release    build for Apple Silicon and Intel, sign anonymously, and zip it for download
set -euo pipefail
cd "$(dirname "$0")"

APP="BudsBar.app"
rm -rf "$APP" build
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"

MODE="${1:-}"
TARGET="$(uname -m)-apple-macos15.0"
[ "$MODE" = "release" ] && TARGET="arm64-apple-macos15.0"
# The compiler also writes down the constant values of the Shortcuts actions, for the step below.
cat > build/protocols.json <<'JSON'
["AppIntent", "EntityQuery", "AppEntity", "TransientEntity", "AppEnum", "AppShortcutProviding",
 "AppShortcutsProvider", "AnyResolverProviding", "AppIntentsPackage", "DynamicOptionsProvider"]
JSON
swiftc -O -wmo -swift-version 5 -target "$TARGET" -parse-as-library -module-name BudsBar \
  -emit-const-values-path build/BudsBar.swiftconstvalues \
  -Xfrontend -const-gather-protocols-file -Xfrontend build/protocols.json \
  Sources/*.swift -o "$APP/Contents/MacOS/BudsBar"
if [ "$MODE" = "release" ]; then
  # Add the Intel half, so one download runs on every Mac.
  swiftc -O -wmo -swift-version 5 -target x86_64-apple-macos15.0 -parse-as-library -module-name BudsBar \
    Sources/*.swift -o build/BudsBar-intel
  lipo -create "$APP/Contents/MacOS/BudsBar" build/BudsBar-intel -output build/BudsBar-universal
  mv build/BudsBar-universal "$APP/Contents/MacOS/BudsBar"
fi
cp Info.plist "$APP/Contents/Info.plist"

# Describe the app's actions to the Shortcuts app and Siri. This tool comes with Xcode;
# without it the app still builds, only its Shortcuts actions are missing.
if PROCESSOR=$(xcrun --find appintentsmetadataprocessor 2>/dev/null); then
  ls "$PWD"/Sources/*.swift > build/sources.txt
  echo "$PWD/build/BudsBar.swiftconstvalues" > build/constvalues.txt
  "$PROCESSOR" --output "$APP/Contents/Resources" \
    --toolchain-dir "$(dirname "$(dirname "$(dirname "$PROCESSOR")")")" \
    --module-name BudsBar --sdk-root "$(xcrun --show-sdk-path)" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
    --platform-family macOS --deployment-target 15.0 --target-triple "$TARGET" \
    --source-file-list build/sources.txt --swift-const-vals-list build/constvalues.txt \
    --binary-file "$APP/Contents/MacOS/BudsBar" \
    --bundle-identifier local.budsbar.mac \
    --deployment-aware-processing --no-app-shortcuts-localization --force >build/intents.log 2>&1 \
    || { cat build/intents.log; echo "warning: Shortcuts actions were not generated"; }
else
  echo "note: Xcode not found, building without Shortcuts actions"
fi

# App icon
swift make-icon.swift build/icon.png
mkdir build/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build

if [ "$MODE" = "release" ]; then
  # A download is signed anonymously, so it carries nobody's name.
  codesign --force --sign - "$APP"
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
  rm -f "BudsBar-$VERSION.zip"
  ditto -c -k --keepParent "$APP" "BudsBar-$VERSION.zip"
  echo "Built $(pwd)/BudsBar-$VERSION.zip"
  exit 0
fi

# Sign with your own certificate when there is one, so macOS keeps the Bluetooth permission across rebuilds.
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $(pwd)/$APP"

if [ "$MODE" = "install" ]; then
  pkill -x BudsBar 2>/dev/null || true
  rm -rf "/Applications/$APP"
  cp -R "$APP" /Applications/
  open "/Applications/$APP"
  echo "Installed to /Applications and opened. Look for the earbuds icon in the menu bar."
fi
