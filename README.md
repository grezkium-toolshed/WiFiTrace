# WiFiTrace

A native macOS menu bar monitor for the question “What changed when my Wi-Fi stalled?” Compare local router replies, radio readings, display modes and process starts on one timeline. WiFiTrace can find a recurring delay, show what ran just before it and compare those moments with quieter parts of the recording.

[MIT licensed](LICENSE) · macOS 14 or later · Swift 6 · No third-party dependencies

## Build and run

Use Xcode with the macOS SDK and Swift 6. Quit a running copy before rebuilding its bundle.

```sh
swift test --jobs 4
./scripts/build-app.sh
open dist/WiFiTrace.app
```

The script compiles a release build, generates the icon, creates the app bundle, and applies and verifies an ad hoc local signature. The local app is not notarized. There is no installer, login item or privileged helper.

## During a call

1. Click the menu bar reading for **Quick View**. Switch between **Overview**, **Wi-Fi** and **Traffic**. The charts show the last five minutes of the live recorder. In the router strip, taller bars mark slower replies or timeouts. Gray marks missing measurements. Each bar covers five seconds and keeps the worst result.
2. Use the flag button to mark the next sample. Right-click the menu bar item for direct access to **Investigate Apps**, **Investigate Timings**, pause and quit. Closing the main window keeps recording.
3. Open **Dashboard** for linked charts covering five minutes to a day. Hover to read a point, click to hold it, or use the event list to jump to a timeout. The pin keeps this window above other windows. In a narrow window use the view picker and **Clues** menu.
4. Open **Apps** to see a process or parent even after its first matching incident. Search for either a parent or its helper. A flag keeps a lead at the top. The pencil gives a process a local display name. The original process label remains visible.
5. In **Timings**, check the predicted and comparison counts, the next estimated time, and any recurring app activity. Flag an incident in **Apps**, **Incidents** or **Timings** to keep its timestamp here. **Show on chart** opens the corresponding reading.
6. In **Incidents**, change **Look back** to compare earlier activity over 10, 20, 30 or 60 seconds. In **Activity**, search app and device changes or enable **Process starts only**. Refresh the snapshot for new readings. Apps and Timings refresh automatically while sampling live history.

The sidebar badges count saved app and time flags. The gear in Quick View and the dashboard’s **…** menu let you change the menu bar reading or open the dashboard directly on click. Choose noise, delay, both, a one-minute router history, transfer rates or the icon alone. In the small menu bar graph each bar covers two seconds. Taller bars indicate longer delays on a logarithmic scale. A full-height bar means a timeout.

## How to interpret an investigation

Imagine a service starts helpers every minute, but slow replies occur every five minutes. Check whether a particular helper started before the first Wi-Fi result update during those stalls, and whether it also ran during normal replies. Several helpers can start together. Process names and CPU use suggest what to test next.

| Observation | What it establishes |
|---|---|
| Observed nearby | WiFiTrace observed a process or app start in the five seconds leading up to the incident, a busy process at onset or a nearby scan request. One overlap is enough to investigate. |
| Repeated timing match | The label appears at least twice, in at least half the measured stall windows, with at least two more matches and a 30 percentage-point advantage over paired comparisons. |
| Wi-Fi results updated | CoreWLAN reported fresh scan results. A single scan can generate several updates. Update counts alone cannot identify the caller. |
| Started before the first update | Among matched stalls with fully observed result updates, the earliest matching start preceded the first update. Result delivery can lag the actual scan. |
| Logged scan request | A readable system log entry identified the requesting process. A parent is attached only for a matching process ID and name observed starting within the previous 15 seconds. The request itself cannot establish the cause of the delay. |
| Access-point change | macOS reported a change of association. A reconnect can trigger it. The app does not identify a mesh node or store access-point addresses. |

**Check Wi-Fi request log after stalls** is optional and off at launch. Enable it under **…** or in **Timings** for the current session. It needs both activity collection and router checks. After a stall the app waits about 12 seconds, then uses a read-only, filtered query for recent system-wide Wi-Fi scan requests. It looks back at most 90 seconds, runs at most once per minute, uses current permissions and never asks to elevate. On failure it stops querying until a retry or sampler restart. Redaction, permissions and changes to macOS log formats can limit the results. An unavailable or quiet log does not rule out a scan. The app never triggers an active Wi-Fi scan. A requester can be a background service, and user permissions can limit which parent labels are visible.

### Timing rules

- A router stall is a timeout, one reply taking at least 500 ms, or two replies of at least 200 ms less than 5.5 seconds apart on the same link. Nearby slow replies form a group.
- Three similarly spaced groups suggest an interval between 20 seconds and 30 minutes. The detector considers both timeout groups and all stalls. It tests later predictions against equal windows halfway between them, adjusting the period only after scoring each prediction. For five-minute intervals a window extends from five seconds before to 15 seconds after the prediction. Short periods use shorter windows.
- A supported repeating pattern requires at least two later hits, at least two measured comparisons, a hit rate of 60% or more and an advantage of at least 30 percentage points. Gaps and unavailable probes are excluded. Two measured misses stop the forecast. This is a retrospective search across candidate intervals. It is not a statistical significance test.
- App launch schedules are detected separately. Helpers sharing a parent and starting within 12 seconds of the first launch count as one group. Timings shows supported schedules for apps near incidents or flagged for review. The paired comparison and the other runs with normal replies help expose background work that also happens without stalls.
- Wi-Fi result schedules are detected independently of router stalls. Multiple updates within 12 seconds of the first one form one group. Once a schedule has support, Timings can keep showing the next group even if normal router replies resume. Open **Review update times** to inspect or flag an individual group.
- The display table in Timings counts groups with at least one stall or timeout. It requires measured probe and result windows and a consistent display category, band and channel. Reported association changes inside a window exclude that group. A change between windows, a different access point, movement or changing workloads can still affect the comparison. The table cannot establish which device caused an issue.
- A noise change requires at least 8 dB in one direction for two readings after three fairly stable readings. A fall is quieter. A connected reading followed by Wi-Fi off or disconnected flags a connection loss. Missing readings are excluded.
- Incident cards report changes before onset and up to ten seconds after the incident. Only events at or before onset contribute to repeated coincidences. CPU is per core, so a process can exceed 100%. The traffic figures measure total Wi-Fi bytes across apps. Traffic peaks above 1 MB/s and at least four times the preceding median stand out in the incident details.

## Reading the charts

- **Noise** comes from [macOS CoreWLAN](https://developer.apple.com/documentation/corewlan/cwinterface/noisemeasurement%28%29). Less negative readings are noisier. Adjust the visual guide to suit your location. **Signal** is the reported received strength. **Transmit rate** is the link rate. A dash means no usable measurement was available.
- **Router delay** measures the local path, which can include a mesh link. With Wi-Fi as the primary route, WiFiTrace sends one small ICMP echo about every two seconds to the current IPv4 gateway. It binds the socket to Wi-Fi and limits it to one hop. A timeout means no accepted reply arrived within 1.2 seconds. Some routers ignore or deprioritize these requests. Radio monitoring can continue without Local Network permission.
- **Overview** compares connected samples with an active external display against built-in-only samples. Purple bars show the external display state. Purple lines show display or Wi-Fi changes. Orange dots mark your readings. Router p95 is the 95th percentile of successful replies. Timeouts are counted separately.
- **Wi-Fi** compares noise or signal with the transmit rate and shows result updates and access-point changes. **Traffic** shows receive and send rates alongside the busiest readable processes for the selected sample. A brief burst of traffic does not by itself identify an app.

For a comparison, keep location, connection and workload steady. Change one thing with permission, observe several cycles, then compare similar windows. Check noise and router delay separately. The app cannot identify a cable fault, measure call quality or assess the full internet path.

## Privacy and storage

- A rolling day of readings stays in `~/Library/Application Support/WiFiTrace/history.sqlite`. Pruning runs at startup and while sampling. Pausing, sleep and screen sleep can leave gaps. Quitting stops the recorder.
- **Record local app, process and device activity** is on by default. It records app launches and exits, process start times and parent labels, up to three busy process names and CPU percentages, total interface rates, USB product changes, volume arrival or removal, power source, and timestamps of Wi-Fi result and association changes. The process sampler uses the current login and root-owned services. Short jobs can escape a two-second sample, parent names can be unavailable or truncated, and one dock can expose several devices.
- The optional scan log can include system-wide caller names. Only short names and event times are stored. IDs used for matching stay in memory. WiFiTrace does not retain raw logs, command lines, Wi-Fi names, IP or MAC addresses, USB serial numbers, display identifiers, volume names, screen contents or meeting details.
- Turning activity off stops new activity collection. Earlier entries remain until pruned or cleared. Time flags expire with local history. App flags and display names are local preferences until removed. **Clear history…** also clears investigation flags and display names. CSV copies remain where you saved them.
- **Export CSV…** exports the selected range with UTC timestamps, radio measurements, display counts and modes, router timings and manual markers. It omits private activity, aliases and investigation flags. **Open CSV…** or drag a WiFiTrace CSV onto a chart to review it separately. The dashboard uses local time. Live recording continues during review unless paused.
- **Copy summary** in Timings omits names by default. Including names is an explicit choice. Review timestamps, any names, and display details before sharing. There are no accounts, analytics, public probe targets or automatic uploads.

## Contributing

Use synthetic examples for issues and tests. Leave private recordings, logs, screenshots with identifying details, names of installed software and machine-specific settings out of submissions. The XCTest target includes timing, missing data, process identity, privacy and backward compatibility examples. Run `swift test --jobs 4` and build the app before submitting a change.

See [LICENSE](LICENSE) for reuse terms.
