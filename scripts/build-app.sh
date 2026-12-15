#!/bin/bash
set -euo pipefail

usage() {
    echo 'Usage: scripts/build-app.sh [--universal] [--output-dir DIRECTORY]' >&2
    exit 2
}

universal=false
output=
while (( $# )); do
    case "$1" in
        --universal) universal=true ;;
        --output-dir)
            [[ -n "${2:-}" ]] || usage
            output=$2
            [[ "$output" == /* ]] || output="$PWD/$output"
            shift ;;
        *) usage ;;
    esac
    shift
done

cd "$(dirname "$0")/.."
app="${output:-$PWD/dist}/WiFiTrace.app"
if [[ -e "$app" || -L "$app" ]]; then
    # Only the default local build may refresh an existing installation.
    if [[ -n "$output" || -L "$app" || -n "$(find "$app" -type l -print -quit)" ]] ||
       [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != local.wifitrace.monitor ]]; then
        echo "Refusing to replace $app." >&2
        exit 1
    fi
fi

flags=(-c release --jobs 4
       -Xswiftc -file-prefix-map -Xswiftc "$PWD/Sources=Sources"
       -Xswiftc -gnone)
if $universal; then
    flags+=(--arch arm64 --arch x86_64)
fi
swift build "${flags[@]}"
bin=$(swift build "${flags[@]}" --show-bin-path)

mkdir -p .build/AppIcon.iconset "$(dirname "$app")"
if [[ ! -f .build/WiFiTrace.icns || scripts/icon.swift -nt .build/WiFiTrace.icns ]]; then
    swift scripts/icon.swift .build/AppIcon.iconset
    iconutil -c icns .build/AppIcon.iconset -o .build/WiFiTrace.icns
fi

# Strip a private copy, keeping SwiftPM's build products intact.
temp=$(mktemp -d "$(dirname "$app")/.wifitrace-build.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
install -m 755 "$bin/WiFiTrace" "$temp/WiFiTrace"
strip -S -x "$temp/WiFiTrace"
if $universal; then
    for arch in arm64 x86_64; do
        lipo "$temp/WiFiTrace" -verify_arch "$arch"
    done
fi
lipo -info "$temp/WiFiTrace"

bundle="$temp/WiFiTrace.app"
if [[ -d "$app" ]]; then
    bundle="$app"
fi
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 644 .build/WiFiTrace.icns LICENSE "$bundle/Contents/Resources/"
install -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
mv -f "$temp/WiFiTrace" "$bundle/Contents/MacOS/WiFiTrace"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --verbose=2 "$bundle"
if [[ "$bundle" != "$app" ]]; then
    mv "$bundle" "$app"
fi
printf 'Ready at %s\n' "$app"
