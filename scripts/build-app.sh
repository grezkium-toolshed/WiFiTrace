#!/bin/bash
set -euo pipefail

usage() {
    echo 'Usage: scripts/build-app.sh [--universal] [--output-dir DIRECTORY] [--identity DEVELOPER_ID]' >&2
    exit 2
}

universal=false
output=
identity=-
while (( $# )); do
    case "$1" in
        --universal) universal=true ;;
        --identity)
            [[ -n "${2:-}" ]] || usage
            identity=$2
            shift ;;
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
source scripts/bundle-links.sh
if [[ "$identity" != - && ( -z "$output" || "$universal" != true ) ]]; then
    echo 'Developer ID builds require --universal and a fresh --output-dir.' >&2
    exit 2
fi
app="${output:-$PWD/dist}/WiFiTrace.app"
if [[ -e "$app" || -L "$app" ]]; then
    # Only the default local build may refresh an existing installation.
    if [[ -n "$output" ]] || ! check_bundle_links "$app" ||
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
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 644 .build/WiFiTrace.icns LICENSE "$bundle/Contents/Resources/"
licenses=(.build/artifacts/*/Sparkle/LICENSE)
[[ ${#licenses[@]} == 1 && -f "${licenses[0]}" ]]
install -m 644 "${licenses[0]}" "$bundle/Contents/Resources/Sparkle-LICENSE"
install -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
mv -f "$temp/WiFiTrace" "$bundle/Contents/MacOS/WiFiTrace"
plutil -lint "$bundle/Contents/Info.plist"
# The non-sandboxed app uses Sparkle's in-process downloader. Leave out
# optional XPC services, headers, debug symbols and development tools.
framework="$bundle/Contents/Frameworks/Sparkle.framework"
runtime="$framework/Versions/B"
original="$bin/Sparkle.framework/Versions/B"
mkdir -p "$runtime"
install -m 755 "$original/"{Autoupdate,Sparkle} "$runtime/"
for part in Resources Updater.app; do
    ditto --norsrc --noextattr --noacl "$original/$part" "$runtime/$part"
done
ln -s B "$framework/Versions/Current"
for part in Sparkle Autoupdate Updater.app Resources; do
    ln -s "Versions/Current/$part" "$framework/$part"
done
check_bundle_links "$bundle"
if $universal; then
    for binary in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
        for arch in arm64 x86_64; do
            lipo "$runtime/$binary" -verify_arch "$arch"
        done
    done
fi

sign=(--force --sign "$identity")
if [[ "$identity" == - ]]; then
    sign+=(--timestamp=none)
else
    sign+=(--options runtime --timestamp)
fi
for part in "$runtime/Autoupdate" "$runtime/Updater.app" "$framework" "$bundle"; do
    codesign "${sign[@]}" "$part"
done
codesign --verify --deep --strict --all-architectures --verbose=2 "$bundle"
if [[ -d "$app" ]]; then
    mv "$app" "$temp/previous.app"
fi
if ! mv "$bundle" "$app"; then
    if [[ -d "$temp/previous.app" ]]; then mv "$temp/previous.app" "$app"; fi
    exit 1
fi
printf 'Ready at %s\n' "$app"
