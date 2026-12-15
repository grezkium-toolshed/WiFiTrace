# How to interpret an investigation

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

## Timing rules

- A router stall is a timeout, one reply taking at least 500 ms, or two replies of at least 200 ms less than 5.5 seconds apart on the same link. Nearby slow replies form a group.
- Three similarly spaced groups suggest an interval between 20 seconds and 30 minutes. The detector considers both timeout groups and all stalls. It tests later predictions against equal windows halfway between them, adjusting the period only after scoring each prediction. For five-minute intervals a window extends from five seconds before to 15 seconds after the prediction. Short periods use shorter windows.
- A supported repeating pattern requires at least two later hits, at least two measured comparisons, a hit rate of 60% or more and an advantage of at least 30 percentage points. Gaps and unavailable probes are excluded. Two measured misses stop the forecast. This is a retrospective search across candidate intervals. It is not a statistical significance test.
- App launch schedules are detected separately. Helpers sharing a parent and starting within 12 seconds of the first launch count as one group. Timings shows supported schedules for apps near incidents or flagged for review. The paired comparison and the other runs with normal replies help expose background work that also happens without stalls.
- Wi-Fi result schedules are detected independently of router stalls. Multiple updates within 12 seconds of the first one form one group. Once a schedule has support, Timings can keep showing the next group even if normal router replies resume. Open **Review update times** to inspect or flag an individual group.
- The display table in Timings counts groups with at least one stall or timeout. It requires measured probe and result windows and a consistent display category, band and channel. Reported association changes inside a window exclude that group. A change between windows, a different access point, movement or changing workloads can still affect the comparison. The table cannot establish which device caused an issue.
- A noise change requires at least 8 dB in one direction for two readings after three fairly stable readings. A fall is quieter. A connected reading followed by Wi-Fi off or disconnected flags a connection loss. Missing readings are excluded.
- Incident cards report changes before onset and up to ten seconds after the incident. Only events at or before onset contribute to repeated coincidences. CPU is per core, so a process can exceed 100%. The traffic figures measure total Wi-Fi bytes across apps. Traffic peaks above 1 MB/s and at least four times the preceding median stand out in the incident details.


## Reading the graphs

**All graphs** opens by default. Drag left or right across a graph to highlight the same time range on every row. The time axis holds still while you drag. Press Escape to cancel or release to open the inspector. Right-click a dashboard graph and choose **Inspect visible range** to review the entire time axis.

![A selection on Router delay lines up with noise, signal, clarity, link rate, traffic and CPU](range-selection.png)

The inspector takes a snapshot of the selected interval. It includes readings and known events at both edges. Missing readings stay blank. The summary describes the graph you dragged on. Click a low or high value to jump to its time. **Typical** is the median of the available values. Router timeouts appear separately and never count as a reply time. Click the timeout count to locate the first one.

Use **Events**, **Apps**, **Devices** and **Readings** to check what changed. Select **Inspect 15 seconds** to examine an individual point, then **Back to range** to return. Reopen the range to include events that arrived late. Quick View supports the same gestures on its live graphs. When a CSV review is open, its own dashboard stays separate from Quick View’s live readings.

### Compare within the selected range

Select **Compare** at the bottom of the range inspector. If you already clicked a graph point, reading or event, the split follows that choice. Otherwise WiFiTrace looks first for a manual marker, then a display change, then another device change. Within each group it uses the one closest to the middle. With no matching event it starts in the middle.

- Use **Split at** to choose a change or the midpoint. Click the graph or use the arrows to adjust by individual readings. The two-way arrow beside a marker or device event compares that exact time. Several changes can share a timestamp.
- The blue bar marks **Before** and the purple bar marks **After** in this view. The graph keeps its normal quality colors. The table uses only samples inside your original selection. A sample exactly at the split belongs to **After**. **Skip 10 s on each side** excludes the transition from ten seconds before the split up to, but excluding, ten seconds after it. The unshaded gap shows what was omitted. The option turns off if either side is ten seconds or shorter.
- Compare typical values and the number of readings behind them. Parentheses show how many values were available when some are missing. A dash means no value. A change needs at least two valid readings on each side. Signal and noise are measured in dBm, and their differences in dB. Clarity is calculated for each paired reading before taking the median.
- Router delay uses successful replies. The slow-reply percentage counts replies that took at least 100 ms. The timeout percentage counts unanswered checks out of replies plus timeouts. Disabled and unavailable checks are excluded. Compare both percentages, especially when the two periods differ in length.
- For link rate, traffic or CPU, the table also includes the graph you dragged on. A different process can top the CPU list in each sample.

**Back to range** keeps the split selected. Review **Events** for concurrent changes or gaps, including a possible Wi-Fi handoff. If a cable swap left the display mode unchanged, click **Mark** when you make the swap. Repeat a test with the Mac in place and the workload held steady. A single comparison cannot identify the physical cause.

### Inspect one point

Click a chart to open a 15-second window. Each side covers 7.5 seconds and the selected instant belongs to the second half for app comparisons. A click on a dense graph picks a measurement near the clicked height, which keeps short spikes reachable when a graph column holds many samples. Select an event to align the graphs with its timestamp. A reading can be up to 3.5 seconds away. The footer shows the actual sample time. A late log result keeps its original event time.

![A 15-second view with the event list next to the aligned readings](inspector.png)

**Center here** moves the window to the selection. The arrows move 15 seconds at a time. **Show on chart** returns to the selected point in a five-minute range. **Done** returns to the previous view. A partial window means the recording ends early, starts late or has an internal gap. Live windows can fill in as the next few samples arrive.

On the dashboard and in the inspector, the purple bar under the noise graph means an external display was active. Purple lines mark a change of display or Wi-Fi state. Blue dots indicate activity, orange marks are manual markers and red triangles show unanswered router checks. Move the dashed noise guide under **… → Noise guide**. Labels use the same fixed scale in every recording so that changing a personal guide never rewrites the interpretation.

### Reading guides

Click **Good / Review / Poor** above the graphs or in either inspector to see the ranges. A green check means good, a yellow triangle means review and a red cross means poor. Each rating describes one measurement. For example, −75 dBm noise is high, but a −42 dBm signal still gives 33 dB of clarity. Always check the delay and clarity alongside noise.

On the noise, signal strength, clarity (SNR) and router delay graphs, the fill matches the line’s rating and fades toward the bottom. Gaps and dashes mean no reading. Each column keeps the worst rating in it when zoomed out. Select a point to check the individual sample. The Wi-Fi link rate, transfer rates and CPU graphs keep their own colors because a high value can be normal.

| Reading | Labels | What to try |
| --- | --- | --- |
| Signal in dBm | Strong at −67 or higher, fair from −74 to −68, weak at −75 or lower | Move closer to the router or mesh point and check the same task again. |
| Background noise in dBm | Quiet at −90 or lower, moderate from −89 to −81, high at −80 or higher | Move one accessory or cable at a time, keeping the Mac in place. Check clarity too. |
| Clarity in dB | Clear at 25 or higher, fair from 20 to 24, low below 20 | Compare signal and noise. A fall in clarity can come from either one. |
| Router reply in milliseconds | Quick below 50, elevated from 50, slow from 100 and very slow from 200 | Compare a quiet period with a busy one. Check whether missed replies occur when the graph changes. |

These are WiFiTrace's practical guides. Signal requirements vary with the hardware and task. [Apple describes when a Mac starts looking for another access point](https://support.apple.com/en-euro/guide/deployment/dep98f116c0f/web), and [Cisco Meraki explains why the signal-to-noise gap matters for calls](https://documentation.meraki.com/Wireless/Design_and_Configure/Architecture_and_Best_Practices/Signal-to-Noise_Ratio_%28SNR%29_and_Wireless_Signal_Strength). A threshold alone cannot establish that a call failed.

[CoreWLAN](https://developer.apple.com/documentation/corewlan/cwinterface/noisemeasurement%28%29) supplies Wi-Fi measurements. Missing values are excluded. Clarity uses signal and noise from the same observation. The link rate describes the radio link, while traffic measures total interface use in bytes per second. A high transfer rate can be entirely normal. Top process CPU shows the busiest observed process at each point, which can change from sample to sample. One CPU core counts as 100%.

When Wi-Fi is the primary route, WiFiTrace sends one small ICMP echo to the local IPv4 gateway about every two seconds. It binds to the Wi-Fi interface and limits the request to one hop. A timeout means no accepted reply arrived within 1.2 seconds. Some routers ignore or deprioritize these requests. A VPN, Ethernet route or Local Network permissions may prevent a measurement. Gaps, disabled checks and unavailable routes are excluded from the reply counts.

In Quick View the router strip keeps the worst observation in each five-second interval. Green bars indicate replies below 50 ms, yellow bars indicate 50 to under 200 ms, and red bars indicate 200 ms or more or a timeout. The tallest bars are timeouts. Gray marks intervals without measurements. The optional menu bar history covers one minute in two-second columns with a logarithmic delay scale.

## Comparing one change

**Apps** lists a parent or helper even after a single observed start. Search the **All** list if a job ran without a delay. A flag keeps an app at the top. The pencil sets a local nickname. Expand an app's numbers for typical signal, noise and clarity, the slowest successful router reply and the number of unanswered checks. Each radio value needs two valid observations on that side. Nearby launches can share the same samples. Inspect a partial window directly when the app cannot fairly compare the two halves.

Use **Clues → Compare before and after** to compare a marker or a device change over 1, 5 or 15 minutes on each side. For a specific change, choose **Compare** in **Activity → Devices** or the two-way arrow beside the event in the 15-second view. This works for display, USB, Bluetooth input, audio route, volume and power changes. Several events with the same timestamp share one comparison. For example, a dock can provide both a display and USB devices. The list shows all changes at that instant.

![Devices in a 15-second window alongside noise, clarity and router graphs](devices.png)

*Synthetic example. The display and USB hub changed together. Either could be worth testing separately.*

These fixed windows always skip the ten seconds immediately before and after the change. They flag gaps, other device changes or markers and detected changes of Wi-Fi state, channel or access point. The Overview table groups connected samples across the selected range by active display. A different location, background transfer or unobserved mesh switch can affect either comparison.

**Typical** means the median. **95% within** estimates how quickly 95 out of 100 successful replies arrived. Timeouts count separately. A short sample can make this estimate unstable.

In **Activity**, filter by events, devices or process starts. In **Incidents**, change the look-back interval to 10, 20, 30 or 60 seconds. Those two lists show a snapshot. Refresh them for newer readings. **Apps** and **Timings** refresh while live sampling continues.
