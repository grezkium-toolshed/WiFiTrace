#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/bundle-links.sh"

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
if ! check_bundle_links "$app" || [[ ! -d "$source/Frameworks/Sparkle.framework" ]] ||
   [[ "$(plutil -extract CFBundleIdentifier raw "$source/Info.plist")" != local.wifitrace.monitor ]]; then
    echo "Expected WiFiTrace with only the standard Sparkle framework links." >&2
    exit 1
fi
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"

mkdir -p "$(dirname "$dmg")"
temp=$(mktemp -d "$(dirname "$dmg")/.wifitrace-dmg.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
root="$temp/image"
copy="$root/WiFiTrace.app/Contents"
# Include only the signed app's known files, never neighboring build artifacts.
mkdir -p "$copy/MacOS" "$copy/Resources" "$copy/_CodeSignature"
install -m 755 "$source/MacOS/WiFiTrace" "$copy/MacOS/"
install -m 644 "$source/Info.plist" "$copy/"
install -m 644 "$source/Resources/"{WiFiTrace.icns,LICENSE,Sparkle-LICENSE} "$copy/Resources/"
mkdir -p "$copy/Frameworks"
ditto --norsrc --noextattr --noacl "$source/Frameworks/Sparkle.framework" "$copy/Frameworks/Sparkle.framework"
install -m 644 "$source/_CodeSignature/CodeResources" "$copy/_CodeSignature/"
check_bundle_links "$root/WiFiTrace.app"
codesign --verify --deep --strict --all-architectures --verbose=2 "$root/WiFiTrace.app"
diff --no-dereference -qr "$app" "$root/WiFiTrace.app"
if LC_ALL=C grep -aFq -e '/Users/' -e '/private/var/folders/' -e '/private/tmp/' "$copy/MacOS/WiFiTrace"; then
    echo 'The executable contains a local path. Check the build before packaging.' >&2
    exit 1
fi
ln -s /Applications "$root/Applications"

result="$temp"
if diskutil image create from --help >/dev/null 2>&1; then
    create=(diskutil image create from --format UDZO --volumeName WiFiTrace "$root")
    if ! LC_ALL=C "${create[@]}" "$result/$name" 2>&1 | tee "$temp/create.log"; then
        # Some hosts intermittently report 156 at the end of creation. Never
        # reuse a partial image, retry other errors or skip verification.
        grep -Eq 'Disk image operation failed with error code 156([^0-9]|$)' "$temp/create.log" || exit 1
        echo 'diskutil reported error 156. Retrying once in a fresh directory.' >&2
        result="$temp/retry"
        mkdir "$result"
        "${create[@]}" "$result/$name"
    fi
else
    hdiutil create -volname WiFiTrace -srcfolder "$root" -fs HFS+ -format UDZO \
        -nospotlight -srcowners off "$result/$name"
fi
hdiutil verify "$result/$name"
# Use a relative filename in the checksum so it is portable across machines.
(cd "$result" && shasum -a 256 -- "$name" > "$name.sha256")
mv -n "$result/$name" "$result/$name.sha256" "$(dirname "$dmg")/"
(cd "$(dirname "$dmg")" && shasum -a 256 -c -- "$name.sha256")
printf 'Ready at %s\n' "$dmg"
