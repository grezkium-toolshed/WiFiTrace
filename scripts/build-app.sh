#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/WiFiTrace.app"
if [[ -e "$app" ]]; then
    identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)
    if [[ -L "$app" || "$identifier" != local.wifitrace.monitor ]]; then
        echo "Unexpected application at $app. Leaving it unchanged." >&2
        exit 1
    fi
fi
swift build -c release --jobs 4
bin=$(swift build -c release --show-bin-path)
mkdir -p .build/AppIcon.iconset "$app/Contents/MacOS" "$app/Contents/Resources"
if [[ ! -f .build/WiFiTrace.icns || scripts/icon.swift -nt .build/WiFiTrace.icns ]]; then
    swift scripts/icon.swift .build/AppIcon.iconset
    iconutil -c icns .build/AppIcon.iconset -o .build/WiFiTrace.icns
fi
cp .build/WiFiTrace.icns "$app/Contents/Resources/WiFiTrace.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin/WiFiTrace" "$app/Contents/MacOS/WiFiTrace.new"
mv -f "$app/Contents/MacOS/WiFiTrace.new" "$app/Contents/MacOS/WiFiTrace"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
printf 'Ready at %s\n' "$app"
