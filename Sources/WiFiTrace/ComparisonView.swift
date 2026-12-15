import SwiftUI

struct CompareChangeButton: View {
    let monitor: Monitor
    let time: Date
    @State private var target: Monitor.Inspection?

    var body: some View {
        Button {
            target = .init(id: time)
        } label: {
            Label("Compare", systemImage: "arrow.left.arrow.right")
        }
        .controlSize(.small)
        .help("Compare signal, noise, clarity and router replies before and after this change")
        .accessibilityLabel("Compare before and after this change")
        .sheet(item: $target) { point in
            ComparisonView(monitor: monitor, at: point.id)
        }
    }
}

struct ComparisonView: View {
    let monitor: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Date?
    @State private var minutes = 5
    @State private var result: ChangeComparison?
    @State private var loaded = false

    init(monitor: Monitor, at time: Date? = nil) {
        self.monitor = monitor
        _selected = State(initialValue: time)
    }

    private struct Request: Equatable {
        let latest: Date?
        let source: String?
        let selected: Date?
        let minutes: Int
    }

    var body: some View {
        let request = Request(latest: monitor.reviewName == nil ? monitor.latest?.time : nil,
                              source: monitor.reviewName, selected: selected, minutes: minutes)
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Before and after").font(.title2.bold())
                Spacer()
                Text(monitor.reviewName != nil ? "Imported recording" : monitor.running ? "Live history" : "Local history")
                    .foregroundStyle(.secondary)
            }
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result {
                Picker("Change", selection: Binding(get: { result.time }, set: { selected = $0 })) {
                    ForEach(result.anchors) { anchor in
                        Text(stamp(anchor.id) + " · " + anchor.label).lineLimit(1).tag(anchor.id)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Picker("Each side", selection: $minutes) {
                    ForEach([1, 5, 15], id: \.self) { Text("\($0) min").tag($0) }
                }.pickerStyle(.segmented)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if result.anchor.changes.count > 1 || result.anchor.label.count > 38 {
                            Text(result.anchor.changes.joined(separator: "\n"))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("The 10 seconds on each side of the change are excluded.")
                            .foregroundStyle(.secondary)
                        readings(result)
                        notes(result)
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if selected != nil {
                ContentUnavailableView {
                    Label("This change is no longer in history", systemImage: "clock")
                } actions: {
                    Button("Show latest change") { selected = nil }
                }
            } else {
                ContentUnavailableView {
                    Label("No markers or device changes", systemImage: "flag")
                } description: {
                    if monitor.reviewName != nil {
                        Text("Open a recording with a marker or a display change to compare readings.")
                    } else {
                        Text("Record a few minutes, mark the moment you swap a cable, then keep recording. A marker works even if the display stays on.")
                    }
                }
            }
            Divider()
            HStack {
                if monitor.reviewName == nil {
                    Button(monitor.wantsMarker ? "Marking…" : "Mark next sample") {
                        monitor.mark()
                        dismiss()
                    }
                    .disabled(!monitor.running || monitor.wantsMarker || monitor.loadingRecording)
                    .help("Mark a change in live history and return to the chart")
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540, height: 525)
        .onExitCommand { dismiss() }
        .onChange(of: monitor.reviewName) { loaded = false; selected = nil; result = nil }
        .task(id: request) {
            let rows = monitor.snapshot()
            let next = await Task.detached(priority: .userInitiated) {
                ChangeComparison(rows, selected: request.selected, minutes: request.minutes)
            }.value
            guard !Task.isCancelled else { return }
            result = next
            // Keep the inspected device fixed as newer changes arrive.
            if selected == nil { selected = next?.time }
            loaded = true
        }
    }

    private func stamp(_ time: Date) -> String {
        time.formatted(.dateTime.day().month(.abbreviated).hour().minute().second())
    }

    private func readings(_ result: ChangeComparison) -> some View {
        let a = result.before, b = result.after
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            GridRow {
                Text("Reading")
                Text("Before")
                Text("After")
                Text("Change")
            }.font(.headline)
            Divider()
            GridRow {
                Text("Samples")
                Text("\(a.summary.count)")
                Text("\(b.summary.count)")
                Text("≈ \(minutes * 30) expected").foregroundStyle(.secondary)
            }
            GridRow {
                Label("Signal", systemImage: "wifi").foregroundStyle(TraceInk.radio)
                value(a.medianSignal, a.signalCount)
                value(b.medianSignal, b.signalCount)
                change(a.medianSignal, b.medianSignal, more: "stronger", less: "weaker")
            }
            GridRow {
                Label("Noise", systemImage: "waveform").foregroundStyle(TraceInk.radio)
                value(a.summary.medianNoise, a.summary.noiseCount)
                value(b.summary.medianNoise, b.summary.noiseCount)
                change(a.summary.medianNoise, b.summary.medianNoise, more: "noisier", less: "quieter")
            }
            GridRow {
                Label("Clarity", systemImage: "antenna.radiowaves.left.and.right").foregroundStyle(TraceInk.radio)
                value(a.medianClarity, a.clarityCount, unit: "dB")
                value(b.medianClarity, b.clarityCount, unit: "dB")
                change(a.medianClarity, b.medianClarity, more: "clearer", less: "less clear")
            }
            GridRow {
                Label("95% within", systemImage: "clock").foregroundStyle(TraceInk.delay)
                replies(a.summary)
                replies(b.summary)
                change(a.summary.p95, b.summary.p95, more: "slower", less: "faster", unit: "ms")
            }
            GridRow {
                Text("Timeouts")
                timeouts(a.summary)
                timeouts(b.summary)
                Text("Missed checks").foregroundStyle(.secondary)
            }
        }.monospacedDigit()
    }

    private func change(_ before: Double?, _ after: Double?, more: String, less: String,
                        unit: String = "dB") -> Text {
        guard let before, let after else { return Text("Unavailable").foregroundStyle(.secondary) }
        let delta = after - before
        let magnitude = abs(delta).formatted(.number.precision(.fractionLength(0...1)))
        if abs(delta) < 0.05 { return Text("No change").foregroundStyle(.secondary) }
        return Text("\(magnitude) \(unit) " + (delta > 0 ? more : less))
    }

    private func value(_ reading: Double?, _ count: Int, unit: String = "dBm") -> some View {
        VStack(alignment: .leading) {
            Text(reading.map { $0.formatted() + " " + unit } ?? "—")
            Text(count == 1 ? "1 reading" : "\(count) readings").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func replies(_ summary: Summary) -> some View {
        VStack(alignment: .leading) {
            Text(summary.p95.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " ms" } ?? "—")
            let count = summary.attempts - summary.timeoutCount
            Text(count == 1 ? "1 reply" : "\(count) replies").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func timeouts(_ summary: Summary) -> Text {
        summary.attempts == 0 ? Text("No checks") : Text("\(summary.timeoutCount) of \(summary.attempts)")
    }

    @ViewBuilder private func notes(_ result: ChangeComparison) -> some View {
        if result.endedEarly {
            Text(monitor.reviewName == nil && monitor.running
                ? "Still collecting after the change until " + stamp(result.end) + "."
                : "This history ends before the full after period.")
                .foregroundStyle(TraceInk.warning)
        }
        if result.before.incomplete || (result.after.incomplete && !result.endedEarly) {
            Text("Part of the comparison is missing. Gaps can skew the results.").foregroundStyle(TraceInk.warning)
        }
        if result.wifiChanged {
            Text("The Wi-Fi connection, channel or access point also changed.").foregroundStyle(TraceInk.warning)
        }
        if result.anotherChange {
            Text("Other device changes or markers occurred in this period.")
                .foregroundStyle(TraceInk.warning)
        }
        Text("Signal, noise and clarity show typical values. About 95 in 100 router replies arrived within the time shown. Timeouts count separately.")
            .font(.caption).foregroundStyle(.secondary)
        Text("Timing alone can’t prove the cause. Repeat in the same place with similar use.")
            .foregroundStyle(.secondary)
    }
}
