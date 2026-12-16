# Contributing to WiFiTrace

## Reporting a bug

Tell us what you were trying to do, what you clicked, what you expected and what happened. Include your macOS and WiFiTrace versions. If a graph looks wrong, mention the time range, the units and whether you were watching live readings or reviewing a CSV.

For example, “I clicked a red triangle in the five-minute view. The 15-second view opened, but the missed reply was outside the window.”

Keep recordings, system logs, databases, passwords and other credentials private. A short description is usually enough. If you need a screenshot, recreate the problem with example values and generic names. Check for network names, device labels and file paths before posting an issue or sending a pull request.

## Running WiFiTrace locally

Use Xcode with Swift 6 on macOS 14 or later. The Swift package uses Apple frameworks and XCTest.

```sh
swift test --jobs 4
./scripts/build-app.sh --output-dir "$PWD/dist/dev"
```

Use a fresh output directory when building another copy. Run one copy of the app at a time. For a focused test, pass `--filter` and the relevant XCTest class or method to `swift test`.

## Where to start

- [Monitor.swift](Sources/WiFiTrace/Monitor.swift) records the readings.
- [Timeline.swift](Sources/WiFiTrace/Timeline.swift) supplies the graphs.
- [MomentEvidence.swift](Sources/WiFiTrace/MomentEvidence.swift) lines events up with the readings in the 15-second view.
- [Analysis.swift](Sources/WiFiTrace/Analysis.swift) looks for patterns over longer periods. The [investigation guide](Docs/Investigating.md#timing-rules) explains what counts as a match.

## Before opening a pull request

- If you’re fixing a bug you can reproduce, add a test that fails before the fix. Keep personal recordings out of tests.
- Keep the original timestamp when an event arrives late. A missing reading, a zero and a router timeout mean different things.
- Make sure each optional measurement can be turned off without hiding the others. Avoid starting Wi-Fi scans or sending checks to additional network destinations.
- For a UI change, try narrow and wide windows, light and dark mode, gaps in recordings and activity recording turned off.
- Describe what you tested. Mention any hardware or permissions someone else will need to reproduce the result.

See [privacy controls](Docs/Privacy.md), [distribution](Docs/Distribution.md) and the [MIT license](LICENSE).
