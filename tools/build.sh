#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
build="$root/.build"
app="$build/Firefox PiP Tray.app"
mkdir -p "$app/Contents/MacOS" "$build/ModuleCache"
cp Sources/PiPTray/Info.plist "$app/Contents/Info.plist"
if [[ "${1:-}" == "--validation" ]]; then
    /usr/libexec/PlistBuddy -c "Add :TrayValidationLog string" \
      -c "Set :TrayValidationLog $build/native-validation.log" "$app/Contents/Info.plist"
fi

target="$(uname -m)-apple-macosx14.0"
swiftc -swift-version 5 -O -target "$target" -module-cache-path "$build/ModuleCache" \
    Sources/PiPTray/*.swift -o "$app/Contents/MacOS/FirefoxPiPTray"
codesign --force --sign - --identifier ro.vladvisinescu.firefox-pip-tray \
    --requirements '=designated => identifier "ro.vladvisinescu.firefox-pip-tray"' "$app"
echo "$app"
