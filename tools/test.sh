#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache
for suite in Layout Browser; do
    case "$suite" in
        Layout) module=TrayLayout ;;
        Browser) module=BrowserSupport ;;
    esac
    swiftc -module-cache-path .build/ModuleCache "Sources/PiPTray/$module.swift" \
        "Validation/${suite}Checks.swift" -o ".build/${suite}Checks"
    ".build/${suite}Checks"
done
swiftc -module-cache-path .build/ModuleCache Sources/PiPTray/BrowserPlayers.swift \
    Validation/SnapChecks.swift -o .build/SnapChecks
.build/SnapChecks
