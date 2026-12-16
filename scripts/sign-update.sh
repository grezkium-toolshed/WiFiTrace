#!/bin/bash
set -euo pipefail

if [[ $# != 1 || "$1" != *.dmg ]]; then
    echo 'Usage: scripts/sign-update.sh PATH/WiFiTrace-VERSION.dmg' >&2
    exit 2
fi
image=$1
[[ "$image" == /* ]] || image="$PWD/$image"
cd "$(dirname "$0")/.."
info=Resources/Info.plist
account=$(plutil -extract CFBundleIdentifier raw "$info")
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
key=$(plutil -extract SUPublicEDKey raw "$info")
name="WiFiTrace-$version.dmg"
directory=$(dirname "$image")
destination="$directory/appcast.xml"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]]
[[ -f "$image" && ! -L "$image" && "$(basename "$image")" == "$name" ]]
if [[ -e "$destination" || -L "$destination" ]]; then
    echo "Refusing to overwrite $destination." >&2
    exit 1
fi

tools=(.build/artifacts/*/Sparkle/bin)
[[ ${#tools[@]} == 1 && -x "$tools/generate_appcast" ]]
[[ "$("$tools/generate_keys" --account "$account" -p)" == "$key" ]] || {
    echo 'The update key does not match the app.' >&2
    exit 1
}
codesign --verify --strict "$image"
xcrun stapler validate "$image"
spctl --assess --type open --context context:primary-signature "$image"
temp=$(mktemp -d "$directory/.wifitrace-feed.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
cp "$image" "$temp/$name"
base="https://github.com/grezkium-toolshed/WiFiTrace/releases"
url="$base/download/v$version/"
"$tools/generate_appcast" --account "$account" --maximum-deltas 0 --maximum-versions 1 \
    --download-url-prefix "$url" --link "$base/tag/v$version" "$temp"
feed="$temp/appcast.xml"
value() { xmllint --nonet --xpath "string($1)" "$feed"; }
[[ "$(value 'count(/rss/channel/item)')" == 1 ]]
[[ "$(value '/rss/channel/*[local-name()="bundleIdentifier"]')" == "$account" ]]
[[ "$(value '/rss/channel/item/*[local-name()="version"]')" == "$build" ]]
[[ "$(value '/rss/channel/item/*[local-name()="shortVersionString"]')" == "$version" ]]
[[ "$(value '/rss/channel/item/enclosure/@url')" == "$url$name" ]]
[[ "$(value '/rss/channel/item/enclosure/@length')" == "$(stat -f %z "$image")" ]]
signature=$(value '/rss/channel/item/enclosure/@*[local-name()="edSignature"]')
[[ -n "$signature" ]]
"$tools/sign_update" --account "$account" --verify "$image" "$signature"
"$tools/sign_update" --account "$account" --verify "$feed"
mv -n "$feed" "$destination"
printf 'Verified signed update at %s\n' "$destination"
