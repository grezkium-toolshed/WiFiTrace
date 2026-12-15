#!/bin/bash
set -euo pipefail

if [[ $# != 2 || "$1" != *.app || "$2" != *.dmg ]]; then
    echo 'Usage: scripts/build-dmg.sh PATH/WiFiTrace.app PATH/OUTPUT.dmg' >&2
    exit 2
fi
app=$1
dmg=$2
[[ "$app" == /* ]] || app="$PWD/$app"
[[ "$dmg" == /* ]] || dmg="$PWD/$dmg"
name=$(basename "$dmg")
for file in "$dmg" "$dmg.sha256"; do
    if [[ -e "$file" || -L "$file" ]]; then
        echo "Refusing to overwrite $file." >&2
        exit 1
    fi
done

source="$app/Contents"
if [[ ! -d "$app" || -L "$app" || -n "$(find "$app" -type l -print -quit)" ]] ||
   [[ "$(plutil -extract CFBundleIdentifier raw "$source/Info.plist")" != local.wifitrace.monitor ]]; then
    echo "Expected a WiFiTrace app bundle without symlinks." >&2
    exit 1
fi
codesign --verify --strict --verbose=2 "$app"

mkdir -p "$(dirname "$dmg")"
temp=$(mktemp -d "$(dirname "$dmg")/.wifitrace-dmg.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
root="$temp/image"
copy="$root/WiFiTrace.app/Contents"
# Include only the signed app's known files, never neighboring build artifacts.
mkdir -p "$copy/MacOS" "$copy/Resources" "$copy/_CodeSignature"
install -m 755 "$source/MacOS/WiFiTrace" "$copy/MacOS/"
install -m 644 "$source/Info.plist" "$copy/"
install -m 644 "$source/Resources/"{WiFiTrace.icns,LICENSE} "$copy/Resources/"
install -m 644 "$source/_CodeSignature/CodeResources" "$copy/_CodeSignature/"
codesign --verify --strict --verbose=2 "$root/WiFiTrace.app"
if LC_ALL=C grep -aFq -e '/Users/' -e '/private/var/folders/' -e '/private/tmp/' "$copy/MacOS/WiFiTrace"; then
    echo 'The executable contains a local path. Check the build before packaging.' >&2
    exit 1
fi
ln -s /Applications "$root/Applications"

if diskutil image create from --help >/dev/null 2>&1; then
    diskutil image create from --format UDZO --volumeName WiFiTrace "$root" "$temp/$name"
else
    hdiutil create -volname WiFiTrace -srcfolder "$root" -fs HFS+ -format UDZO \
        -nospotlight -srcowners off "$temp/$name"
fi
hdiutil verify "$temp/$name"
# Use a relative filename in the checksum so it is portable across machines.
(cd "$temp" && shasum -a 256 -- "$name" > "$name.sha256")
mv -n "$temp/$name" "$temp/$name.sha256" "$(dirname "$dmg")/"
(cd "$(dirname "$dmg")" && shasum -a 256 -c -- "$name.sha256")
printf 'Ready at %s\n' "$dmg"
