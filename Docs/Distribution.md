# Building a Mac disk image

## Build a local copy

Use a Mac with Xcode, a macOS SDK and Swift 6. Start in a clean checkout. Use a fresh output directory so another running copy is left intact.

```sh
set -e
swift test --jobs 4
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
output="$PWD/dist/$version"
./scripts/build-app.sh --universal --output-dir "$output"
./scripts/build-dmg.sh "$output/WiFiTrace.app" "$output/WiFiTrace-$version.dmg"
(cd "$output" && shasum -a 256 -c "WiFiTrace-$version.dmg.sha256")
```

`build-app.sh` builds for Apple silicon and Intel, creates the icon and strips debug symbols from a copy of the executable. It bundles Sparkle and its license without the development tools or optional XPC services. It signs the helpers, framework and app in that order. By default it uses an ad hoc signature for local testing.

`build-dmg.sh` checks the framework links and signatures, adds a shortcut to Applications, verifies the image and writes a SHA-256 checksum file. It won’t overwrite an existing image or checksum.

If macOS reports disk image error 156 during creation, the script retries once in a fresh staging directory. A second failure, another error or a failed verification stops packaging. Keep the error output when reporting a failure and remove private paths before sharing it.

Mount the DMG read-only, compare the app with the copy you built and check the Applications link. Eject the image when you’re done. The checksum verifies the contents of the download. For a copy other people can install, follow the signing and notarization steps below.

## Before you publish

Check the repository and branch you plan to publish. Review the files, commit history, author details and tags for personal information or credentials. Check screenshots, release attachments, issues, pull requests and workflow logs too. Keep local recordings and build products out of the source tree. Check the license, links and contributor instructions, then run the tests and build from a clean checkout of the release commit.

## Preparing a public download

Keep signing identities, notarization credentials and build artifacts outside Git. Before public distribution, follow [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/) and [workflow guidance](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

1. Confirm the release commit, version, bundle identifier, license and approved signing identity. Review the tracked files and commit metadata for private material.
2. Build the universal bundle in a fresh directory. Pass `--identity "$DEVELOPER_ID"` to `build-app.sh` with the approved Developer ID Application certificate name or fingerprint. This signs each component with the hardened runtime and a secure timestamp. Verify both architectures, team identifiers and the signed bundle before packaging.
3. Build the disk image from that bundle, sign the image and submit the distribution image for notarization. Review the result, staple the accepted ticket to the image and validate it. Resolve any [notarization issues](https://developer.apple.com/documentation/security/resolving-common-notarization-issues) before distribution.
4. Recreate the SHA-256 checksum after signing and stapling. Test that same DMG on a clean Mac with Gatekeeper enabled, including an offline launch. Check both processor architectures and the oldest supported macOS version.
5. Test first launch with router checks enabled and disabled, local network permission denied if prompted, and a route where router checks are unavailable. Verify that the delay probe targets only the local gateway. Confirm signal and noise still work with router checks off.
6. Preserve the existing bundle identifier across upgrades. Test a saved activity opt-out and a missing preference with previously recorded activity. Neither should start recording new names. Check sleep and wake, the menu bar, a real display or marker split, CSV review and quitting.

## Signed updates from 1.5.0 onward

Use an increasing numeric `CFBundleVersion` and a three-part `CFBundleShortVersionString` for every stable release. The Apple signing identity and Sparkle Ed25519 key are separate. Protect both. Keep the Sparkle private key in the signing Mac’s Keychain under the app’s bundle identifier. Keep a secure backup outside Git. Only the matching public key belongs in `SUPublicEDKey`. WiFiTrace requires a signed feed and signed image. Loss of the update key can require users to reinstall manually.

After stapling, use the same source tree that built the app and a fresh release folder containing the final disk image. The following commands create the checksum and a signed, single-version [Sparkle appcast](https://sparkle-project.org/documentation/publishing/).

```sh
set -e
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
name="WiFiTrace-$version.dmg"
final="$PWD/dist/$version/Notarized"
(cd "$final" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
./scripts/sign-update.sh "$final/$name"
```

Check the bundle identifier, build number, minimum macOS version, GitHub download URL, file size and signatures in the feed. Changing the DMG after this point would invalidate the checksum and update signature. The scripts finish locally without uploading anything.

Attach the DMG, its checksum and `appcast.xml` to the same stable `vX.Y.Z` release in `grezkium-toolshed/WiFiTrace`. Check the release notes and download links before marking it as the latest release. Download the files while signed out of GitHub and compare them with the originals.

Versions up to 1.4.1 need one manual upgrade. For later versions, test updating from the previous release. Try skipping the update, checking again manually, confirming installation and relaunching. Make sure history and privacy settings carry over.

## Check the menu bar and inspector

Launch with a narrow dashboard, then repeat with a wide dashboard and an external screen if available. Confirm that the menu bar reading appears, updates and opens Quick View. Right-click it to check the controls.

Switch sections in Quick View, close it and reopen it. Check that the selected section stays the same. Quit with Quick View open, then repeat with it closed. Confirm that the process exits without a popover warning.

Open a graph point, then drag across a range with several events. Scroll the readings, switch to **Compare**, move the split and go back. Check **Inspect 15 seconds**, **Back to range**, **Show on chart**, Escape and **Done**. Confirm that live readings continue and the selected range survives navigation.

Choose a range that shows three busy processes and an app launch among the first three events. Switch between **Readings**, **Apps** and **Devices**. The CPU readings and launch should stay in separate rows. Click the launch and check that the graph selects the right time. Look in Console for recursive layout warnings, AttributeGraph cycles or duplicate row IDs. Keep recordings and logs on the test Mac.
