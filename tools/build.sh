#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
build="$root/.build"
app="$build/Fox PiP Tray.app"
mkdir -p "$app/Contents/MacOS" "$build/ModuleCache" "$build/AppIcon.iconset" "$app/Contents/Resources"
swift -module-cache-path "$build/ModuleCache" tools/Icon.swift "$build/AppIcon.iconset"
iconutil -c icns "$build/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp Sources/PiPTray/Info.plist "$app/Contents/Info.plist"
if [[ "${1:-}" == "--validation" ]]; then
    /usr/libexec/PlistBuddy -c "Add :TrayValidationLog string" \
      -c "Set :TrayValidationLog $build/native-validation.log" "$app/Contents/Info.plist"
fi

target="arm64-apple-macosx14.0"
swiftc -swift-version 5 -O -target "$target" -module-cache-path "$build/ModuleCache" \
    Sources/PiPTray/*.swift -o "$app/Contents/MacOS/FoxPiPTray"
codesign --force --sign - --identifier ro.vladvisinescu.firefox-pip-tray \
    --requirements '=designated => identifier "ro.vladvisinescu.firefox-pip-tray"' "$app"
echo "$app"
