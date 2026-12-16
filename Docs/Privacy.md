# Privacy and data controls

Your Wi-Fi history stays on your Mac. Use the **…** menu in the dashboard or the gear in Quick View to choose what WiFiTrace records. Closing the window leaves the recorder running. To stop it, pause or quit from the menu bar.

## What is measured

| Setting | Default | What WiFiTrace saves on your Mac |
| --- | --- | --- |
| Wi-Fi and displays | On | Time, connection state, signal, noise, band, channel, channel width, transmit link rate, active display count and modes, and any markers you add |
| Measure router delay | On | How long each reply took, or whether the check timed out, was turned off or was unavailable |
| Measure Wi-Fi traffic | On | Total bytes per second sent and received over Wi-Fi across all apps |
| App, process and device activity | Off | Apps opening and closing, process starts and parents, up to three busy process names and CPU readings, peripheral changes, power source, Wi-Fi scan result updates and changes to the Wi-Fi connection |
| Check Wi-Fi request log after stalls | Off at each launch | Which processes requested scans and when, if macOS makes that information available. Requires both activity recording and router checks. |

WiFiTrace never saves raw system logs, command lines, screen contents or meeting details. There are no fields in the history for network names, IP or MAC addresses, USB serial numbers or display IDs. Identifiers used to match processes and devices stay in memory.

An app or device name can still reveal personal information. If you turn on activity recording, check the labels before sharing a screenshot.

### What happens when I upgrade?

Your saved choices carry over. If there’s no saved setting for activity recording, it stays off even if your history contains app names. Turn it on under **…** if you want to resume. Older versions grouped traffic and activity together. If you’d turned that setting off, traffic measurement starts off too.

### Why does macOS ask for Local Network access?

WiFiTrace sends a small ping to your router every two seconds when Wi-Fi is the primary connection and an IPv4 gateway is available. You can decline [Local Network access](https://support.apple.com/guide/mac-help/control-access-to-your-local-network-on-mac-mchla4f49138/mac) or turn off router checks and still see signal and noise.

Some routers ignore pings or give them a low priority. A missed reply on its own doesn’t tell you whether a call was interrupted.

### Which processes can WiFiTrace see?

WiFiTrace checks processes belonging to the signed-in user and services running as root. A short job can start and finish between checks. macOS can shorten or hide the parent’s name.

The optional scan log check uses the permissions you already have. macOS may hide details. Seeing fresh Wi-Fi results tells you when they arrived. To see which process requested a scan, WiFiTrace needs a matching entry in the system log.

## Peripherals and limitations

- **USB and disks.** WiFiTrace saves a shortened USB product label. One hub can produce several entries. It records when a volume mounts or unmounts without saving its name. Opening a DMG can produce a volume event.
- **Bluetooth.** macOS can list a mouse, keyboard, controller or trackpad in the [HID registry](https://developer.apple.com/documentation/hiddriverkit/match-criteria). WiFiTrace records the kind of device when it appears or disappears. It doesn’t search for nearby devices or record what you type.
- **Audio.** WiFiTrace sees changes to the default input and output and the type of connection, such as HDMI, USB or Bluetooth. It never records audio. Two devices of the same type can look identical. An app may use a different input or output from the system default.
- **Displays.** A display mode can change while the cable stays connected. You can also swap cables without changing the mode. Click **Mark** to record the time yourself. Brief changes and gaps in the recording can leave events out.

## Retention and sharing

WiFiTrace stores its history in `~/Library/Application Support/WiFiTrace/history.sqlite`. It removes readings older than 24 hours at startup and while recording. If the Mac sleeps or you pause or quit the app, cleanup can wait until recording resumes. Turning a setting off stops new readings. It leaves the old ones in place until they expire or you clear them.

Time flags expire with the readings. App flags and nicknames stay in local preferences until you remove them. **Clear history…** removes the app’s readings, flags and nicknames. It leaves exported files, backups and snapshots alone. It can’t guarantee secure erasure from the disk.

- **Connection summary** previews times, measurements and findings without names or addresses.
- **Export CSV…** includes the selected range with UTC times, radio measurements, display counts and modes, router checks and markers. It omits process, peripheral, CPU and traffic information, nicknames and investigation flags.
- **Open CSV…** opens a WiFiTrace recording read-only. The dashboard displays local times. Live sampling continues separately unless paused.
- **Copy summary** in **Timings** excludes names by default. Including them takes an explicit choice.

Before you share anything, check timestamps, labels and display details. For a public bug report, describe what happened and include only the details needed to reproduce it. Please keep personal logs and recordings private.

## Software updates

From version 1.5.0, WiFiTrace asks once about daily checks. Choose **Manual Only** or close the app without answering to leave them off. **Check for Updates…** dismisses the question and checks once without changing your preference. You can switch **Check daily for updates** on or off from the dashboard, Quick View or the menu bar.

WiFiTrace checks the latest public [release on GitHub](https://github.com/grezkium-toolshed/WiFiTrace/releases) over HTTPS. GitHub sees your IP address and normal request headers. WiFiTrace sends no readings, activity, device names, network identifiers, account credentials or analytics. It saves your preference, check times and latest version information on your Mac, separately from your Wi-Fi history.

Daily checks run only while WiFiTrace is open, at least 24 hours after the last attempt. A manual check resets that timer. You can retry a failed check yourself. No background service runs after you quit.

**Review & Install…** asks [Sparkle](https://sparkle-project.org/) to fetch the signed update feed for that version. When you confirm, Sparkle downloads the signed disk image from GitHub. System profiling and unattended installation are off. **View Release** opens the public release page in your browser. If you hide or skip a version, WiFiTrace remembers that choice locally. You can still find the release with a manual check.

### Buy Me a Coffee

The support link opens the creator’s page in your browser only when you choose it in the dashboard or Quick View. The link contains no measurements, identifiers or tracking parameters. The website has its own privacy practices.
