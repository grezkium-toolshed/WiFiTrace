# Building a Mac disk image

## Local candidate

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

The app script generates the icon, builds both Apple silicon and Intel slices and strips a private copy. It bundles the pinned Sparkle runtime and its license, leaving out development tools and optional XPC services. It signs the helpers, framework and app in that order. The default signature is ad hoc. The disk image script checks the framework links and signatures, stages the complete app with an Applications link, verifies the image and creates a portable SHA-256 sidecar. It refuses to overwrite an existing image or checksum.

If macOS reports disk image error 156 during creation, the script retries once in a fresh staging directory. A second failure, another error or a failed verification stops packaging. Keep the error output when reporting a failure and remove private paths before sharing it.

Mount the disk image read-only and compare its app with the staged bundle. Check the Applications link, then eject. These are local test artifacts. A successful integrity check alone does not establish a trusted developer identity.

## Reviewing the source for publication

Confirm which repository should become public and which copies should stay private. Review all visible branches, tags, previous revisions, Git author and committer fields, screenshots, release assets, issue and pull request history, and workflow logs. Use synthetic examples only. Check the license, links and contributor guidance, then run the test and build instructions in a clean checkout of the exact candidate. Keep recordings, personal instructions, build outputs and credentials out of the source archive.

## Preparing a public download

Keep signing identities, notarization credentials and build artifacts outside Git. Before public distribution, follow [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/) and [workflow guidance](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

1. Confirm the release commit, version, bundle identifier, license and approved signing identity. Review the tracked files and commit metadata for private material.
2. Build the universal bundle in a fresh directory. Pass `--identity "$DEVELOPER_ID"` to `build-app.sh` with the approved Developer ID Application certificate name or fingerprint. This signs each component with the hardened runtime and a secure timestamp. Verify both architectures, team identifiers and the signed bundle before packaging.
3. Build the disk image from that bundle, sign the image and submit the distribution image for notarization. Review the result, staple the accepted ticket to the image and validate it. Resolve any [notarization issues](https://developer.apple.com/documentation/security/resolving-common-notarization-issues) before distribution.
4. Regenerate the SHA-256 sidecar after signing and stapling. Use the final exact bytes for testing and distribution. Test a downloaded copy on a clean Mac with Gatekeeper enabled, including an offline launch. Check both supported processor architectures and the oldest supported macOS version.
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

Check the feed’s bundle identifier, build, minimum system, versioned GitHub URL, size and signatures. Keep the final bytes unchanged. The scripts do not upload files or create a release.

After release approval, attach the reviewed DMG, its checksum and `appcast.xml` to the same stable `vX.Y.Z` release in `grezkium-toolshed/WiFiTrace`. Check the release notes and download links before making it the latest release. Download the assets anonymously and compare them with the reviewed bytes. Older versions through 1.4.1 need one manual upgrade. Test subsequent updates from the previous release, including Skip, manual check, confirmation, relaunch and preservation of history and consent.

## Check the menu bar and inspector

Launch with a narrow dashboard, then repeat with a wide dashboard and an external screen if available. Confirm that the menu bar reading appears, updates and opens Quick View. Right-click it to check the controls.

Switch sections in Quick View, close it and reopen it. Check that the selected section stays the same. Quit with Quick View open, then repeat with it closed. Confirm that the process exits without a popover warning.

Open a graph point, then drag across a range with several events. Scroll the readings, switch to **Compare**, move the split and go back. Check **Inspect 15 seconds**, **Back to range**, **Show on chart**, Escape and **Done**. Confirm that live readings continue and the selected range survives navigation.

In a synthetic range with three CPU leaders and an app launch among the first three events, switch between **Readings**, **Apps** and **Devices**. Check that the CPU rows and launch event remain distinct and that clicking the event selects its time. Review Console for a recursive layout warning, an AttributeGraph cycle or duplicate row IDs. Keep real readings and diagnostic logs local.
