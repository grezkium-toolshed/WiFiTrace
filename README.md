# WiFiTrace

**What changed when my Wi-Fi slowed down?** WiFiTrace is a native Mac menu bar app that puts Wi-Fi noise, signal and router replies on the same timeline. Click a spike to inspect the surrounding 15 seconds, including app and device activity if you chose to record it.

[MIT license](LICENSE) · macOS 14 or later · Swift 6 · No third-party dependencies

![WiFiTrace Overview with noise falling after a display change and a brief delay to the router](Docs/overview.png)

*All screenshots use synthetic readings. The example shows a change in timing. It takes a separate test to identify the cause.*

## Try it on a Mac

Build from source with Xcode and Swift 6. Quit any running copy before rebuilding its app bundle.

```sh
swift test --jobs 4
./scripts/build-app.sh
open dist/WiFiTrace.app
```

This creates a locally signed app. There is no login item, account or privileged helper. See [building a disk image](Docs/Distribution.md) for a universal Mac build and the steps for public distribution.

## Find the moment a call stuttered

1. Open **Overview** for noise and router delay. The menu bar opens **Quick View** with the last five minutes. Closing the dashboard keeps the recorder running.
2. Click **Mark** when something happens. A manual marker is useful when a cable or port swap leaves the display mode unchanged.
3. Click any graph to inspect 7.5 seconds on each side of the point. Select **Events**, **Apps**, **Devices** or **Readings**. Click an event to line up all the graphs. Right-click a dashboard graph to zoom or flag a time.
4. Choose **All graphs** to compare readings over five minutes to a day. Click a graph label to expand it. In a narrow window, use the view picker at the top left.
5. In **Activity → Devices**, click **Compare** beside a change to see whether it lasted. You can also use **Clues** to compare a manual marker, check a recurring pattern in **Timings**, or preview a **Connection summary** before copying it.

![A 15-second inspection with synchronized Wi-Fi, router, traffic and CPU graphs next to the events list](Docs/inspector.png)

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
<summary>See all graphs and the menu bar view</summary>

<img src="Docs/all-graphs.png" alt="Eight aligned graphs show two drops in signal clarity, one during weak signal and one during high noise" width="64%"> <img src="Docs/quick-view.png" alt="Quick View in the menu bar showing a recurrent delay" width="33%">

Follow the two red dips in **Signal clarity (SNR)**. During the first, signal strength drops while noise stays low. During the second, noise rises while the signal stays strong. The router takes longer to reply both times.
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
