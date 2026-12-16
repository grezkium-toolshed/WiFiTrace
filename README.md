# WiFiTrace

**What changed when my Wi-Fi slowed down?** WiFiTrace is a native Mac menu bar app that puts Wi-Fi noise, signal and router replies on the same timeline. Drag across a graph to compare readings before and after a change, or click a spike for the surrounding 15 seconds.

[**Download WiFiTrace 1.5.0 for Mac (.dmg)**](https://github.com/grezkium-toolshed/WiFiTrace/releases/download/v1.5.0/WiFiTrace-1.5.0.dmg) · [SHA-256 checksum](https://github.com/grezkium-toolshed/WiFiTrace/releases/download/v1.5.0/WiFiTrace-1.5.0.dmg.sha256) · [Release notes](https://github.com/grezkium-toolshed/WiFiTrace/releases/tag/v1.5.0)

macOS 14 or later · Apple silicon and Intel · [MIT license](LICENSE)

## Install WiFiTrace

1. If WiFiTrace is already running, right-click its menu bar icon and choose **Quit WiFiTrace**. Closing the dashboard leaves the recorder running.
2. Open the downloaded disk image and drag **WiFiTrace** to **Applications**.
3. Eject the disk image and open **WiFiTrace** from **Applications**. The dashboard opens on **All graphs** with live readings.

The download is signed with Developer ID and notarized by Apple. WiFiTrace runs without an account, login item or privileged helper.

WiFiTrace checks the local Wi-Fi router every two seconds when a suitable IPv4 route is available. If macOS asks for [Local Network access](https://support.apple.com/guide/mac-help/control-access-to-your-local-network-on-mac-mchla4f49138/mac), this is what the check is for. You can turn off **… → Measure router delay** and keep the signal and noise graphs. Ethernet, a VPN or an IPv6-only network can leave router timing unavailable.

### Keeping WiFiTrace up to date

**Using 1.4.1 or earlier?** Install 1.5.0 once from the DMG above to get in-app updates.

WiFiTrace asks once whether to check GitHub daily. Choose **Manual Only** or **Check Daily**. You can change this later in the dashboard’s **…** menu or by right-clicking the menu bar icon. Choosing **Check for Updates…** dismisses the question and checks once without changing your daily setting.

When a newer version is available, the dashboard and Quick View show a banner, and an arrow appears in the menu bar. Choose **Review…** to see the release, then **Review & Install…** to open the installer. You decide when to restart. Hiding or skipping a release silences reminders for that version. A newer release brings the banner back.

<details>
<summary>Advanced users · Build from source</summary>

Use Xcode with Swift 6. Swift Package Manager downloads the checksum-pinned [Sparkle](https://sparkle-project.org/) update framework. Quit any running copy before rebuilding its app bundle.

```sh
swift test --jobs 4
./scripts/build-app.sh
open dist/WiFiTrace.app
```

This creates a locally signed app. See [building a disk image](Docs/Distribution.md) for a universal Mac build and distribution instructions.

</details>

## Why I built WiFiTrace

I was trying to figure out why my Teams calls kept breaking up at home. Was the signal weak? Was my Mac switching between mesh access points? Did the router need an update?

Then I unplugged the HDMI cable. The Wi-Fi noise dropped.

A tug on the cable had bent the connection months earlier, but the monitor still worked. Switching to another HDMI port on the same monitor made the Wi-Fi steadier. I couldn’t tell whether the cable or the port was responsible, but I finally had a change I could repeat.

That’s why you can drag across a graph and compare the readings on either side of a change. Try it the next time you unplug a cable, move a dock or close a door.

![The All graphs dashboard shows two drops in signal clarity, one during weak signal and one during high noise](Docs/all-graphs.png)

*All screenshots use synthetic readings.* Follow the two red dips in **Signal clarity (SNR)**. During the first, signal strength drops while noise stays low. During the second, noise rises while the signal stays strong. The router takes longer to reply both times.

## Find the moment a call stuttered

1. The dashboard opens on **All graphs**. Choose a span from five minutes to a day. Click a graph label to expand it or choose **Overview** for noise and router delay. Closing the dashboard keeps the recorder running.
2. Click **Mark** when something happens. A manual marker is useful when a cable or port swap leaves the display mode unchanged.
3. **Drag across a graph** to highlight the same interval on every row. Release to review the selected graph’s low, median and high readings. Click an extreme or a timeout to jump to it. Right-click a dashboard graph for **Inspect visible range**, zoom and flags.
4. Choose **Events**, **Apps**, **Devices** or **Readings** to see what happened. Click a point and choose **Inspect 15 seconds** to look closer, then **Back to range**. A single click on a dashboard graph opens the 15-second view directly.
5. Choose **Compare** in the range inspector to see the two sides of a change. For recurring issues, check **Timings**. Use **Clues** to preview a **Connection summary** before copying it.

![A selected router delay interval with reply times, a timeout and recorded events](Docs/range-inspector.png)

## Did disconnecting a display help?

Drag from a little before the change to a little after it. Choose **Compare** and check **Split at**. Select a different event, click the graph or use the arrows to move the split. **Skip 10 s on each side** leaves out the brief transition. **Back to range** returns to the same selection.

![A synthetic display change with noise, signal, clarity, router delay and missed checks side by side](Docs/range-comparison.png)

In this example, noise fell from −74 to −91 dBm. That is **17 dB quieter**. Signal strength barely changed. Clarity improved and the router stopped missing checks. The USB hub and audio route also changed, so repeat the test with one variable at a time. See [how the comparison works](Docs/Investigating.md#compare-within-the-selected-range).

## Read the numbers

Click the **Good / Review / Poor** key above the graphs to see the [reading ranges](Docs/reading-ranges.png). A green check means good, a yellow triangle means worth reviewing and a red cross means poor. Each reading gets its own rating. A dash means no data.

| Measurement | Which way is better? | Example |
| --- | --- | --- |
| Signal strength | Closer to zero is stronger | −55 dBm is stronger than −75 dBm. |
| Background noise | More negative is quieter | −95 dBm is quieter than −75 dBm. |
| Signal clarity, also called SNR | A bigger gap is better | Signal of −60 dBm and noise of −90 dBm give 30 dB of clarity. |
| Router delay | Lower is faster | 6 ms means a local round trip took six milliseconds. |

A strong signal can still be hard to hear above nearby noise. Compare the three Wi-Fi readings with the actual router replies. WiFiTrace measures the local path, which can include a mesh link. Internet speed, call quality and the physical source of interference remain outside this measurement.

<details>
<summary>See Overview and the menu bar view</summary>

<img src="Docs/overview.png" alt="Overview compares noise with router delay and display changes" width="64%"> <img src="Docs/quick-view.png" alt="Quick View in the menu bar showing a recurrent delay" width="33%">
</details>

## Look for a pattern

Enable **Record local app, process and device activity** under **…** to see app starts, parent processes, CPU use and device changes. In **Apps**, choose **All** to search for a helper that ran without a stall. Expand an entry to compare typical readings before and after a launch. **Activity → Devices** shows recorded peripheral changes. **Timings** checks whether a recurring delay and a suspected trigger also occur at other times.

See [the investigation guide](Docs/Investigating.md) for graph markers, thresholds, scan requests and the evidence behind each finding.

## Privacy

- A rolling day of readings stays on your Mac. New installations start with radio and display readings, aggregate Wi-Fi traffic and a small check to the local router. Named activity is opt-in. You can turn each optional sensor off.
- WiFiTrace does not start Wi-Fi scans, inspect packets, collect audio or record keystrokes. There are no analytics or automatic uploads.
- Optional update checks contact GitHub. Wi-Fi history and activity stay on your Mac.
- The connection summary and CSV omit app and accessory names. Review times and measurements before sharing. Timings has a separate option to include names.
- See [what is stored and how to clear it](Docs/Privacy.md).

## Contribute

Report a reproducible symptom and the expected graph or reading. Use synthetic data for examples. [Contributing](CONTRIBUTING.md) explains how to build, test and protect private information.

## Support WiFiTrace

If WiFiTrace helped you track down a connection problem, you can [buy me a coffee](https://buymeacoffee.com/Grezak). WiFiTrace is free and open source. All features are available to everyone.
