# Contributing to WiFiTrace

A helpful bug report describes what you were trying to find, what you clicked, what appeared and what you expected. Include the macOS and WiFiTrace versions and whether this happened live or during CSV review. For a graph issue, specify the time range and the units.

Use invented readings, generic process names and synthetic screenshots. Keep recordings, system logs, real device and network names, local databases, credentials and private paths out of issues, commits and pull requests.

## Development

Use Xcode with Swift 6 on macOS 14 or later. The Swift package uses Apple frameworks and XCTest.

```sh
swift test --jobs 4
./scripts/build-app.sh --output-dir "$PWD/dist/dev"
```

Use a fresh output directory when building another copy. Run one copy of the app at a time. For a focused test, pass `--filter` and the relevant XCTest class or method to `swift test`.

The recorder lives in `Monitor.swift`. The immutable `Timeline` drives the graphs, `MomentEvidence` aligns the 15-second inspector, and `Analysis` gathers the longer investigations. The [investigation guide](Docs/Investigating.md) explains the timing rules.

- Preserve the original timestamp for delayed events. Distinguish an unavailable reading from a zero or an unanswered router check.
- Keep optional sensors independent. Show the data that is available and explain missing coverage. Avoid active Wi-Fi scans or extra network targets.
- When fixing a reproducible failure, add a focused synthetic regression case. For visual changes, check narrow and wide windows, light and dark appearances, gaps and disabled activity.
- Describe the behavior you verified and any remaining hardware or permission dependencies.

See [privacy controls](Docs/Privacy.md), [distribution](Docs/Distribution.md) and the [MIT license](LICENSE).
