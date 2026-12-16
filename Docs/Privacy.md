# Privacy and data controls

WiFiTrace runs locally. The dashboard’s **…** menu and the gear in Quick View control sampling. Closing the dashboard leaves the recorder running. Pause it from the menu bar or quit to stop collection.

## What is measured

| Source | New installs | What enters local history |
| --- | --- | --- |
| Wi-Fi and displays | On | Time, connection state, reported signal and noise, band, channel, channel width, transmit link rate, active display count and modes, and manual markers |
| Measure router delay | On | Reply time, timeout, disabled or unavailable. Checks target the current Wi-Fi gateway only. |
| Measure Wi-Fi traffic | On | Total receive and send rates in bytes per second across the Wi-Fi interface |
| App, process and device activity | Off | App opens and exits, observed process starts and parents, up to three busy process names and CPU readings, peripheral changes, power source, Wi-Fi result updates and association changes |
| Check Wi-Fi request log after stalls | Off at each launch | Readable system-wide scan requester labels and event times. Requires activity and router checks. |

Upgrading preserves saved choices. If the activity preference is missing, recording of app, process and device names stays off even when history contains those names. Turn it on explicitly under **…** if you want to resume it. A previous activity opt-out also starts traffic measurement off when migrating from a version that grouped these features.

Router checks send a small ICMP echo to the IPv4 gateway on the primary Wi-Fi route. If there is no suitable route, the check is unavailable. Some routers limit or ignore these checks. Missing replies alone cannot tell you whether calls or internet traffic were disrupted. If macOS asks for [Local Network access](https://support.apple.com/guide/mac-help/control-access-to-your-local-network-on-mac-mchla4f49138/mac), the measurements of signal and noise can continue without router checks.

Process sampling considers the current login and root-owned services. A short job can fall between samples. A parent can be unavailable or have a shortened label. The optional scan log uses existing permissions and may be redacted. A Wi-Fi result update alone cannot identify who requested a scan.

## Peripherals and limitations

- USB changes use a shortened product label. One hub can produce multiple entries. Mounted and unmounted volumes are recorded without volume names. A mounted disk image can also produce a volume event.
- macOS can expose a Bluetooth mouse, keyboard, controller or trackpad through the [HID registry](https://developer.apple.com/documentation/hiddriverkit/match-criteria). WiFiTrace records a generic category when it appears or disappears. It does not scan for nearby devices or record any input.
- Audio changes use transport categories such as HDMI, USB or Bluetooth and changes of the system default input or output. The sampler reads no audio. Two devices of the same type can look identical. An app can use a route different from the system default.
- Display modes can change without unplugging a cable. A physical cable swap can leave all reported modes unchanged. Use **Mark** for a test the Mac cannot see. Brief changes, unavailable device lists and sampling gaps limit coverage.

The recorder does not save raw system logs, command lines, screen contents or meeting details. Its history has no fields for Wi-Fi names, IP or MAC addresses, USB serial numbers or display identifiers. Process and device identifiers needed for matching stay in memory. An app, service or device label can itself contain a name or other identifying text. Treat these labels as private.

## Software updates

In version 1.5.0 and later the dashboard asks once about daily checks. **Manual Only** or closing the app without answering leaves scheduled checks off. Choosing **Check for Updates…** dismisses the question and checks once, leaving your daily preference unchanged. You can turn **Check daily for updates** on or off from the dashboard, Quick View or the menu bar.

Checks request the latest public release of [WiFiTrace on GitHub](https://github.com/grezkium-toolshed/WiFiTrace/releases) over HTTPS. GitHub receives the connection’s IP address and normal request headers. WiFiTrace sends no readings, activity, device names, network identifiers, account credentials or analytics. The preference, check times and latest version information are saved locally, separately from measurement history.

With daily checks enabled, WiFiTrace checks while running when at least 24 hours have passed since the previous attempt. Manual checks also reset this timer. A failed check can be retried manually. There is no separate background service when WiFiTrace is closed.

Choosing **Review & Install…** asks [Sparkle](https://sparkle-project.org/) to fetch the signed update feed for that version. Confirming installation downloads the signed disk image from GitHub’s release infrastructure. System profiling and unattended installation are disabled. **View Release** opens the public release page in your browser. Hiding or skipping a release saves its version locally. You can still find it with a manual check.

## Retention and sharing

History lives at `~/Library/Application Support/WiFiTrace/history.sqlite`. WiFiTrace prunes entries older than 24 hours at startup and while sampling. Pausing, quitting and sleep can leave gaps and delay pruning. Turning off a sensor stops new collection. Existing entries remain visible until pruned or cleared.

Time flags expire with history. App flags and nicknames are local preferences until removed. **Clear history…** removes the app’s records, investigation flags and nicknames. It cannot guarantee secure erasure from storage, backups or snapshots. It leaves files you exported elsewhere untouched.

- **Connection summary** previews times, measurements and findings without names or addresses.
- **Export CSV…** includes the selected range with UTC times, radio measurements, display counts and modes, router checks and markers. It omits process, peripheral, CPU and traffic information, nicknames and investigation flags.
- **Open CSV…** opens a WiFiTrace recording read-only. The dashboard displays local times. Live sampling continues separately unless paused.
- **Copy summary** in **Timings** excludes names by default. Including them takes an explicit choice.

Review all timestamps, labels and display details before sharing an export or screenshot. Use synthetic data for public issue reports.

**Buy Me a Coffee** in the dashboard and Quick View menus opens the creator’s page in your browser only when you choose it. The link contains no measurements, identifiers or tracking parameters. The website has its own privacy practices.
