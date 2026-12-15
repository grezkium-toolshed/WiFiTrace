# WiFiTrace

**What changed when my Wi-Fi slowed down?** WiFiTrace is a native Mac menu bar app that puts Wi-Fi noise, signal and router replies on the same timeline. Drag across a graph to inspect a whole slowdown or click a spike for the surrounding 15 seconds.

[MIT license](LICENSE) · macOS 14 or later · Swift 6 · No third-party dependencies

![The All graphs dashboard shows two drops in signal clarity, one during weak signal and one during high noise](Docs/all-graphs.png)

*All screenshots use synthetic readings.* Follow the two red dips in **Signal clarity (SNR)**. During the first, signal strength drops while noise stays low. During the second, noise rises while the signal stays strong. The router takes longer to reply both times.

## Try it on a Mac

Build from source with Xcode and Swift 6. Quit any running copy before rebuilding its app bundle.

```sh
swift test --jobs 4
./scripts/build-app.sh
open dist/WiFiTrace.app
```

This creates a locally signed app. There is no login item, account or privileged helper. See [building a disk image](Docs/Distribution.md) for a universal Mac build and the steps for public distribution.

## Find the moment a call stuttered

1. The dashboard opens on **All graphs**. Choose a span from five minutes to a day. Click a graph label to expand it or choose **Overview** for noise and router delay. Closing the dashboard keeps the recorder running.
2. Click **Mark** when something happens. A manual marker is useful when a cable or port swap leaves the display mode unchanged.
3. **Drag across a graph** to highlight the same interval on every row. Release to review the selected graph’s low, median and high readings. Click an extreme or a timeout to jump to it. Right-click a dashboard graph for **Inspect visible range**, zoom and flags.
4. Choose **Events**, **Apps**, **Devices** or **Readings** to see what happened. Click a point and choose **Inspect 15 seconds** to look closer, then **Back to range**. A single click on a dashboard graph opens the 15-second view directly.
5. In **Activity → Devices**, click **Compare** beside a change to see whether it lasted. You can also use **Clues** to compare a manual marker, check a recurring pattern in **Timings**, or preview a **Connection summary** before copying it.

![A selected router delay interval with reply times, a timeout and recorded events](Docs/range-inspector.png)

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
- The connection summary and CSV omit app and accessory names. Review times and measurements before sharing. Timings has a separate option to include names.
- See [what is stored and how to clear it](Docs/Privacy.md).

## Contribute

Report a reproducible symptom and the expected graph or reading. Use synthetic data for examples. [Contributing](CONTRIBUTING.md) explains how to build, test and protect private information.
