# WiFiTrace

WiFiTrace is a free Mac menu bar app. If a call breaks up at 10:45, you can go back to 10:45 and see whether the signal dropped, the background noise went up or the router took longer than usual to reply.

[**Download WiFiTrace 1.5.0 for Mac (.dmg)**](https://github.com/grezkium-toolshed/WiFiTrace/releases/download/v1.5.0/WiFiTrace-1.5.0.dmg) · [SHA-256 checksum](https://github.com/grezkium-toolshed/WiFiTrace/releases/download/v1.5.0/WiFiTrace-1.5.0.dmg.sha256) · [Release notes](https://github.com/grezkium-toolshed/WiFiTrace/releases/tag/v1.5.0)

macOS 14 or later · Apple silicon and Intel · [MIT license](LICENSE)

## Install WiFiTrace

1. If WiFiTrace is running, right-click its menu bar icon and choose **Quit WiFiTrace**.
2. Open the DMG, drag **WiFiTrace** to **Applications** and eject the disk image.
3. Open **WiFiTrace** from **Applications**. You can close the window and leave it recording in the menu bar.

The app is signed with Developer ID and notarized by Apple. If macOS asks for [Local Network access](https://support.apple.com/guide/mac-help/control-access-to-your-local-network-on-mac-mchla4f49138/mac), it’s for the check WiFiTrace sends to your router every two seconds. Turn off **… → Measure router delay** if you only want the Wi-Fi readings.

## Why I built WiFiTrace

My Teams calls kept breaking up at home. Was my Mac connecting to the mesh node downstairs? Did the router need an update?

It took me a while to get around to unplugging the HDMI cable. The picture on the monitor was perfectly fine.

Within seconds the Wi-Fi noise dropped. I plugged the cable back in and the noise came back. A tug on the cable had bent the connection months earlier. I still don’t know whether it was the cable, the port or a bit of both. The Wi-Fi has been stable so far on the other HDMI port.

That’s why you can drag across a graph and compare what happened before and after a change.

## Reading the graphs

In the example below, **Signal clarity (SNR)** dips twice. The first time, the signal gets weaker. The second time, the signal stays strong but the background noise rises. Both times the router takes longer to reply.

![Two drops in signal clarity, one when the signal weakens and one when noise rises](Docs/all-graphs.png)

| Reading | What to look for |
| --- | --- |
| Signal strength | Higher is better. −55 dBm is stronger than −75 dBm. |
| Wi-Fi noise | Lower is better. −95 dBm is quieter than −75 dBm. |
| Signal clarity (SNR) | A bigger gap is better. A signal of −60 dBm and noise of −90 dBm give you 30 dB of clarity. |
| Router delay | Lower is better. A reply in 6 ms is quick. A red triangle means the check timed out. |

Green means good, yellow is worth a look and red means poor. A dash means there’s no reading. Click **Good / Review / Poor** above the graphs to see [where the colors change](Docs/reading-ranges.png).

The router check covers the trip from your Mac to your router and back, including any mesh link. Your internet connection can still be slow even when the router replies quickly. Ethernet, a VPN or an IPv6-only network can leave this graph blank.

<details>
<summary>See Overview and Quick View in the menu bar</summary>

<img src="Docs/overview.png" alt="Overview compares noise with router delay and display changes" width="64%"> <img src="Docs/quick-view.png" alt="Quick View in the menu bar showing a recurrent delay" width="33%">
</details>

## Find the moment a call stuttered

- **Click a spike** to see the surrounding 15 seconds.
- **Drag across a graph** to select the same period on every row. Click a high or low reading to jump to it.
- Open **Events**, **Apps**, **Devices** or **Readings**. Select an event to line it up with the graphs.

![A selected stretch of the router delay graph with a timeout and the events around it](Docs/range-inspector.png)

## Did disconnecting a display help?

Click **Mark** when you make a change. It’s handy when you swap cables or ports and your Mac still sees the same monitor.

Drag across the change, choose **Compare** and check **Split at**. Pick an event or click the graph to move the split. **Skip 10 s on each side** leaves out the time it took to make the change.

![Example comparison with a 17 dB drop in noise and a 2 dB increase in signal strength](Docs/range-comparison.png)

In this example, the signal barely changed. Noise fell from −74 to −91 dBm, which is **17 dB quieter**. All 26 checks after the change got a reply.

The **Also recorded** row is worth a look. The USB hub disconnected and the audio output changed too. Try the display on its own and [compare the readings again](Docs/Investigating.md#compare-within-the-selected-range).

## What if it happens every five minutes?

Open **Timings**. If the same app seems to start just before every delay, check how often it also starts when the Wi-Fi is fine.

Turn on **… → Record local app, process and device activity**. In **Apps**, choose **All** and expand an entry to compare readings before and after launch. **Activity → Devices** shows when peripherals came and went.

See [how to investigate recurring delays](Docs/Investigating.md#recurring-delays), including how to check for Wi-Fi scans.

## Privacy

WiFiTrace keeps 24 hours of readings on your Mac. It starts with Wi-Fi and display readings, total Wi-Fi traffic and router checks. Recording app, process and device names is off by default.

WiFiTrace doesn’t start Wi-Fi scans, inspect packets, record audio or log keystrokes. There are no analytics. Optional update checks contact GitHub without sending your readings.

**Clues → Connection summary** and CSV exports leave out app and accessory names. Check the times and details before sharing. [What does WiFiTrace save and how do I clear it?](Docs/Privacy.md)

## Keeping WiFiTrace up to date

If you’re using 1.4.1 or earlier, install the DMG above once to get in-app updates.

Choose **Manual Only** or **Check Daily**. You can change this later in the **…** menu. **Check for Updates…** checks GitHub once and dismisses the question without changing your preference.

When the update banner appears, choose **Review…**, then **Review & Install…** when you’re ready. Hiding or skipping a version stops reminders until the next release.

<details>
<summary>Build from source (advanced)</summary>

Use Xcode with Swift 6. Swift Package Manager downloads [Sparkle](https://sparkle-project.org/) for in-app updates. Quit WiFiTrace before rebuilding it.

```sh
swift test --jobs 4
./scripts/build-app.sh
open dist/WiFiTrace.app
```

This builds a locally signed app. For a build that runs on both Apple silicon and Intel, see [Building a Mac disk image](Docs/Distribution.md).

</details>

## Contribute

Found a bug? Tell us what you clicked, what you expected and what you saw. Please keep personal logs private. [How to report an issue or contribute code](CONTRIBUTING.md)

## Support WiFiTrace

WiFiTrace is free and open source. If it helped you track down a connection problem, you can [buy me a coffee](https://buymeacoffee.com/Grezak).
