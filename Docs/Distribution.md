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

The app script generates the icon, builds both Apple silicon and Intel slices, strips a private copy and applies an ad hoc local signature. The disk image script stages the signed executable, bundle metadata, icon, license and resource signature with an Applications link. It checks the signature, verifies the image and creates a portable SHA-256 sidecar. It refuses to overwrite an existing image or checksum.

If macOS reports disk image error 156 during creation, the script retries once in a fresh staging directory. A second failure, another error or a failed verification stops packaging. Keep the error output when reporting a failure and remove private paths before sharing it.

Mount the disk image read-only and compare its app with the staged bundle. Check the Applications link, then eject. These are local test artifacts. A successful integrity check alone does not establish a trusted developer identity.

## Reviewing the source for publication

Confirm which repository should become public and which copies should stay private. Review all visible branches, tags, previous revisions, Git author and committer fields, screenshots, release assets, issue and pull request history, and workflow logs. Use synthetic examples only. Check the license, links and contributor guidance, then run the test and build instructions in a clean checkout of the exact candidate. Keep recordings, personal instructions, build outputs and credentials out of the source archive.

## Preparing a public download

Keep signing identities, notarization credentials and build artifacts outside Git. Before public distribution, follow [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/) and [workflow guidance](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

1. Confirm the release commit, version, bundle identifier, license and approved signing identity. Review the tracked files and commit metadata for private material.
2. Build the universal bundle in a fresh directory. Replace the ad hoc signature with a Developer ID Application signature using the hardened runtime and a secure timestamp. Verify both architectures and the signed bundle before packaging.
3. Build the disk image from that bundle, sign the image and submit the distribution image for notarization. Review the result, staple the accepted ticket to the image and validate it. Resolve any [notarization issues](https://developer.apple.com/documentation/security/resolving-common-notarization-issues) before distribution.
4. Regenerate the SHA-256 sidecar after signing and stapling. Use the final exact bytes for testing and distribution. Test a downloaded copy on a clean Mac with Gatekeeper enabled, including an offline launch. Check both supported processor architectures and the oldest supported macOS version.
5. Test first launch with router checks enabled and disabled, local network permission denied if prompted, and a route where router checks are unavailable. Verify that only the local gateway is checked. Confirm signal and noise still work with router checks off.
6. Preserve the existing bundle identifier across upgrades. Test a saved activity opt-out and a missing preference with previously recorded activity. Neither should start recording new names. Check sleep and wake, the menu bar, a real display or marker split, CSV review and quitting. Publish only the reviewed version, checksum and release notes.

The scripts perform no Developer ID signing, credential setup, notarization, upload or publication.

## Check the menu bar and inspector

Launch with a narrow dashboard, then repeat with a wide dashboard and an external screen if available. Confirm that the menu bar reading appears, updates and opens Quick View. Right-click it to check the controls.

Switch sections in Quick View, close it and reopen it. Check that the selected section stays the same. Quit with Quick View open, then repeat with it closed. Confirm that the process exits without a popover warning.

Open a graph point, then drag across a range with several events. Scroll the readings, switch to **Compare**, move the split and go back. Check **Inspect 15 seconds**, **Back to range**, **Show on chart**, Escape and **Done**. Confirm that live readings continue and the selected range survives navigation.

In a synthetic range with three CPU leaders and an app launch among the first three events, switch between **Readings**, **Apps** and **Devices**. Check that the CPU rows and launch event remain distinct and that clicking the event selects its time. Review Console for a recursive layout warning, an AttributeGraph cycle or duplicate row IDs. Keep real readings and diagnostic logs local.
