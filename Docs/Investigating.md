# Finding out why your Wi-Fi slowed down

If a call broke up at 10:45 and everything looks fine at 10:50, go back to 10:45 in **All graphs**. Start with **Router delay**. A slow reply means the trip from your Mac to your router and back took longer than usual. If replies stayed quick, the problem may have been further along the connection.

- [What happened during the call?](#reading-the-graphs)
- [Did moving a cable or unplugging a dock help?](#compare-within-the-selected-range)
- [What do the colors and numbers mean?](#reading-guides)
- [Does the same thing happen every few minutes?](#recurring-delays)

## Reading the graphs

Choose a time span from five minutes to a day. Click a graph’s name to enlarge it. Right-click a graph for zoom controls, flags or **Inspect visible range**.

### Inspect one point

Click a spike to see the 7.5 seconds before and after it. If several readings share a column, click near the top of the spike to pick out a high reading. Select an event to line the graphs up with it.

![A 15-second view with the event list next to the aligned readings](inspector.png)

**Center here** moves the 15-second window to the selection. The arrows move it by 15 seconds. **Show on chart** opens a five-minute view around the point. **Done** takes you back.

The footer shows when the Mac took the reading. This can be up to 3.5 seconds from the event. An event that arrives late keeps its original time. For app comparisons, a launch exactly at the selected time counts in the second half.

A partial window means the recording started late, ended early or has a gap. If you’re looking at the last few seconds of a live recording, wait for the next readings.

### Select a longer stretch

Drag either way across a graph. The timeline holds still and the same period lights up on every row. Press Escape to cancel or release the mouse to open the inspector.

![A selection on Router delay lines up with noise, signal, clarity, link rate, traffic and CPU](range-selection.png)

The inspector shows a snapshot of the range, including both ends. The summary follows the graph you dragged on. Click a low or high value to jump to it. Click the timeout count to find the first missed reply. Missing readings stay blank.

Look through **Events**, **Apps**, **Devices** and **Readings**. Choose **Inspect 15 seconds** for a closer look, then **Back to range**. Reopen the range to include events that arrived later.

Quick View supports the same gestures. If you open a CSV in the dashboard, Quick View continues to show live readings.

### Compare within the selected range

If you want to test a cable or dock, leave the Mac in the same place and keep doing the same task. Click **Mark** when you make the change. This gives you a time to come back to even if the Mac sees exactly the same display before and after.

1. Drag from before the change to after it and choose **Compare**.
2. Check **Split at**. Pick a marker or event, click the graph or use the arrows to move one reading at a time. The two-way arrow beside an event jumps straight to a comparison at that time.
3. Blue marks **Before** and purple marks **After**. The line keeps its usual colors. Use **Skip 10 s on each side** to leave out a brief interruption while you reconnect something.
4. Compare the readings and missed replies. Choose **Back to range** to keep the split selected and check **Events** for other changes, like a Wi-Fi reconnect.

If you selected a point, reading or event, WiFiTrace starts the split there. Otherwise it looks for a manual marker, then a display change, then another device change. It uses the event nearest the middle in the first group it finds. With no events it uses the midpoint.

<details>
<summary>How the comparison is calculated</summary>

Only readings in your selection count. A reading exactly at the split belongs to **After**. With **Skip 10 s on each side**, the gap begins ten seconds before the split. Readings resume exactly ten seconds after it. This option needs more than ten seconds on each side.

**Typical** is the median. Numbers in parentheses show how many readings were available when some were missing. A dash means no reading. WiFiTrace needs at least two valid readings on each side to show a change. It measures signal and noise in dBm and their differences in dB. It calculates clarity for each signal and noise pair before taking the median.

Router delay uses successful replies. The slow-reply percentage is the share of replies that took at least 100 ms. The timeout percentage is the share of all checks sent that went unanswered. Disabled or unavailable checks don’t count. Compare the percentages if one side covers more time than the other.

If you dragged on link rate, traffic or CPU, the table includes that measurement too. The busiest process can change between readings.

</details>

### Reading guides

Click **Good / Review / Poor** to see the ranges. Green means good, yellow is worth checking and red means poor. Each color applies to one reading. For instance, −75 dBm is noisy, but with a strong signal of −42 dBm you still have 33 dB of clarity.

| Reading | Labels | What to try |
| --- | --- | --- |
| Signal in dBm | Strong at −67 or higher, fair from −74 to −68, weak at −75 or lower | Move closer to the router or mesh point and check the same task again. |
| Background noise in dBm | Quiet at −90 or lower, moderate from −89 to −81, high at −80 or higher | Move one accessory or cable at a time, keeping the Mac in place. Check clarity too. |
| Clarity in dB | Clear at 25 or higher, fair from 20 to 24, low below 20 | Compare signal and noise. A fall in clarity can come from either one. |
| Router reply in milliseconds | Quick below 50, elevated from 50, slow from 100 and very slow from 200 | Compare a quiet period with a busy one. Check whether missed replies occur when the graph changes. |

Treat these ranges as a guide. What works for a file download may still give you a choppy call. [Apple explains when a Mac looks for another access point](https://support.apple.com/en-euro/guide/deployment/dep98f116c0f/web). [Cisco Meraki explains why the gap between signal and noise matters for calls](https://documentation.meraki.com/Wireless/Design_and_Configure/Architecture_and_Best_Practices/Signal-to-Noise_Ratio_%28SNR%29_and_Wireless_Signal_Strength).

The shading follows the line on the noise, signal, clarity and router delay graphs. When you zoom out, each column keeps the worst rating it contains. Click it to see the individual readings. Gaps and dashes mean there’s no measurement. Link rate, traffic and CPU have their own colors because a high value can be normal.

| Mark on the graph | What happened |
| --- | --- |
| Purple bar below noise | An external display was active. |
| Purple line | The display or Wi-Fi connection changed. |
| Blue dot | WiFiTrace recorded activity. |
| Orange mark | You clicked **Mark**. |
| Red triangle | A router check timed out. |

You can move the dashed line under **… → Noise guide**. The color thresholds stay the same so you can compare different recordings.

<details>
<summary>Where the readings come from</summary>

macOS reports signal and noise through [CoreWLAN](https://developer.apple.com/documentation/corewlan/cwinterface/noisemeasurement%28%29). WiFiTrace uses readings from the same instant to calculate clarity. Missing values are left out.

**Wi-Fi link rate** describes the wireless link. **Download** and **Upload** show how many bytes per second all apps together transferred over Wi-Fi. **Top process CPU** shows the busiest process at each point. One CPU core counts as 100%, so a process can exceed 100%.

When Wi-Fi is the primary route, WiFiTrace sends a small ping (ICMP echo) to the local IPv4 router about every two seconds. Each ping goes over the Wi-Fi interface and can travel just one hop. A timeout means WiFiTrace didn’t get a matching reply within 1.2 seconds. Some routers give pings low priority or ignore them. A VPN, Ethernet route or Local Network permissions may prevent a check. Gaps, disabled checks and unavailable routes don’t count as timeouts.

In Quick View the router strip keeps the worst observation in each five-second interval. Green bars indicate replies below 50 ms, yellow bars indicate 50 to under 200 ms, and red bars indicate 200 ms or more or a timeout. The tallest bars are timeouts. Gray marks intervals without measurements. The optional menu bar history covers one minute in two-second columns with a logarithmic delay scale.

</details>

## Comparing one change

**Clues → Compare before and after** lets you pick a marker or a device change and compare 1, 5 or 15 minutes on either side. You can also choose **Compare** in **Activity → Devices** or the two-way arrow beside an event in the 15-second view.

WiFiTrace can compare displays, USB devices, Bluetooth input devices, audio connections, mounted volumes and power sources. A dock can change several of these at once. Events with the same timestamp share one comparison.

![Devices in a 15-second window alongside noise, clarity and router graphs](devices.png)

In this example, the display and USB hub changed together. Try the display on its own first, then connect the hub and compare again.

These fixed comparisons always skip ten seconds on each side of the change. Look for gaps, other markers and changes in Wi-Fi state, channel or access point. **Overview** also groups connected readings by active display. Moving to another room, starting a large download or switching mesh nodes can affect the results.

**95% within** estimates how quickly 95 out of 100 successful replies arrived. Timeouts count separately. With very few replies, a single slow one can move this number quite a bit.

### Check an app

Turn on **Record local app, process and device activity** first. In **Apps**, choose **All** to find a background process even if it ran only once or the router replied normally. Flag an app to keep it at the top or use the pencil to give it a local nickname.

Expand an entry to see typical signal, noise and clarity before and after launch, the slowest reply and the number of missed checks. Each radio reading needs two valid samples per side. Apps launched close together may share readings. Open the time window directly if one side has too few samples.

In **Activity**, filter by events, devices or process starts. In **Incidents**, change the look-back interval to 10, 20, 30 or 60 seconds. Those two lists show a snapshot. Refresh them for newer readings. **Apps** and **Timings** refresh while live sampling continues.

## Recurring delays

Suppose a background job starts every minute and your calls break up every five minutes. You’ll find the job running near every interruption. You’ll also find it running four times in between without a problem.

Open **Timings** and check both sets of readings. Did the same helper start each time? Did it start before the Wi-Fi results changed? How often did the router reply normally when that happened?

| What WiFiTrace shows | What it means |
| --- | --- |
| Observed nearby | An app or process started in the five seconds before the problem, a process was busy as it began or a Wi-Fi scan request turned up nearby. A single overlap can appear here. |
| Repeated timing match | The same name appeared at least twice and in at least half the measured stalls. It appeared at least twice more during stalls than during comparison periods, with a difference of at least 30 percentage points. |
| Wi-Fi results updated | macOS reported fresh scan results. One scan can produce several updates. They don’t tell you which app requested it. |
| Started before the first update | In the matching stalls with complete records, the earliest matching start came before the first result update. The scan itself may have started earlier. |
| Logged scan request | A system log entry named the process that requested a scan. WiFiTrace shows a parent only if the process ID and name match a start it saw in the previous 15 seconds. The request alone can’t tell you why a reply was slow. |
| Access-point change | The Mac reconnected or may have switched access points. WiFiTrace doesn’t store access-point addresses, so it can’t tell which mesh node the Mac used. |

### Check which process requested a scan

Turn on activity recording and router checks, then choose **Check Wi-Fi request log after stalls** under **…** or in **Timings**. It’s off each time you launch WiFiTrace.

About 12 seconds after a stall, WiFiTrace reads recent Wi-Fi scan requests from the system log. It looks back up to 90 seconds and checks at most once a minute. It uses your current permissions and never starts a scan or requests extra access.

If the query fails, it stops until you retry or restart the recorder. macOS can hide details, restrict access or change the log format. An empty log doesn’t rule out a scan. A system service may have requested it on behalf of an app.

## Timing rules

### What counts as a stall?

WiFiTrace groups nearby slow replies on the same connection. It counts a stall if any of the following happens.

- A router check times out.
- One reply takes at least 500 ms.
- Two replies each take at least 200 ms and arrive less than 5.5 seconds apart.

### When does WiFiTrace call it a pattern?

After three groups with similar spacing, WiFiTrace looks for a regular interval between 20 seconds and 30 minutes. It checks timeouts on their own and then all stalls. For a five-minute interval, it looks from five seconds before each expected time to 15 seconds after it. Shorter intervals use shorter windows.

WiFiTrace also checks an equally long stretch halfway between expected times. It scores each prediction before adjusting the interval. It needs at least two later matches and two measured comparison periods. At least 60% of the predictions must match, and the match rate must beat the halfway periods by at least 30 percentage points.

Gaps and unavailable readings don’t count. Two measured misses stop the predictions. These rules help you find patterns worth checking in a recording. They don’t tell you the probability that a pattern occurred by chance.

### Why does Timings still show activity when replies are back to normal?

WiFiTrace looks for recurring app launches and Wi-Fi updates separately from slow replies.

- **Apps.** Helpers with the same parent that start within 12 seconds of the first launch count as one group. **Timings** shows regular launches near incidents and for apps you’ve flagged.
- **Wi-Fi updates.** Updates within 12 seconds of the first one count as one group. If the updates keep coming, **Timings** can still show when the next group is due. Choose **Review update times** to inspect or flag one.
- **Displays.** The table counts groups with at least one stall or timeout. WiFiTrace needs both router checks and Wi-Fi results, with the same display setup, band and channel throughout each window. It excludes groups where macOS reported a reconnect or access-point change during the window. Moving the Mac or switching networks between windows can still affect the comparison.

### What shows up in an incident?

WiFiTrace flags a change in noise when three fairly steady readings are followed by two readings at least 8 dB higher or lower. A drop means it got quieter. A connected reading followed by Wi-Fi turning off or disconnecting counts as a lost connection. Missing readings don’t count.

An incident shows changes leading up to it and for up to ten seconds afterward. Only events at or before the start count toward a repeated timing match. WiFiTrace highlights traffic above 1 MB/s when it also reaches at least four times the preceding median across all apps.
