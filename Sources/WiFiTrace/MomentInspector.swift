import SwiftUI

struct MomentInspector: View {
    @Bindable var monitor: Monitor
    let time: Date
    var interval: IntervalDetails? = nil
    let reveal: (Date) -> Void
    let dismiss: DismissAction
    @State private var anchor: Date?
    @State private var comparingAt: Date?
    @State private var selection: Date?
    @State private var hover: Date?
    @State private var pane = Pane.events

    private enum Pane: String, CaseIterable {
        case events = "Events", apps = "Apps", devices = "Devices", readings = "Readings"
    }

    private var center: Date { anchor ?? time }
    private var details: IntervalDetails? { anchor == nil ? interval : nil }
    private var selected: Date { selection ?? details?.focus ?? center }
    private var cursor: Date { hover ?? selected }
    private var local: Bool { monitor.reviewName == nil }

    @ViewBuilder var body: some View {
        if let details, let comparingAt {
            RangeComparisonView(details: details, level: monitor.level, initial: comparingAt, dismiss: dismiss) { date in
                pick(date)
                self.comparingAt = nil
            }
        } else {
            inspector
        }
    }

    private var inspector: some View {
        // A point stays live while a dragged interval is a fixed snapshot.
        let _ = local && details == nil ? monitor.latest?.time : nil
        let evidence = details?.evidence ?? monitor.moment(at: center)
        let trace = details?.trace ?? Timeline(evidence.samples, end: evidence.end, span: 15,
                                               fixedRange: true, inspection: evidence.events)
        let row = trace.nearest(to: cursor)
        let range = monitor.recordedRange
        let waiting = details == nil && local && monitor.running && (range?.upperBound ?? .distantPast) < evidence.end
        let activityCount = details?.activityCount ?? evidence.samples.lazy.filter { $0.activity != nil }.count

        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if let details {
                    let span = details.selection
                    Label(span.kind.title, systemImage: span.kind.symbol).font(.title2.bold())
                    Text(span.timeLabel).font(.callout.monospacedDigit())
                    Text(span.durationLabel).font(.callout.weight(.semibold))
                } else {
                    if interval != nil {
                        Button { backToRange() } label: { Label("Back to range", systemImage: "chevron.backward") }
                    }
                    Text("15 seconds").font(.title2.bold())
                    Button { move(-15) } label: { Image(systemName: "chevron.left") }
                        .disabled(range.map { evidence.start <= $0.lowerBound } ?? true)
                        .help("Previous 15 seconds").accessibilityLabel("Previous 15 seconds")
                    Text(stamp(evidence.start) + " – " + stamp(evidence.end))
                        .font(.callout.monospacedDigit())
                    Button { move(15) } label: { Image(systemName: "chevron.right") }
                        .disabled(range.map { evidence.end >= $0.upperBound } ?? true)
                        .help("Next 15 seconds").accessibilityLabel("Next 15 seconds")
                }
                Spacer()
                if waiting {
                    Label("Collecting", systemImage: "clock")
                } else if evidence.incomplete {
                    Label("Partial window", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(TraceInk.warning)
                }
                Text(countLabel(trace.rows.count)).foregroundStyle(.secondary)
                    .help(details == nil ? "Samples recorded in these 15 seconds." :
                          "Only numeric readings for the selected graph contribute to the summary.")
            }.lineLimit(1).minimumScaleFactor(0.82)
            if let details {
                IntervalSummary(details: details, selected: selected, pick: pick)
            }
            HStack(alignment: .top, spacing: 13) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(cursor.formatted(.dateTime.day().month(.abbreviated).hour().minute().second().secondFraction(.fractional(1))))
                            .fontWeight(.semibold)
                        Spacer()
                        if let row {
                            Text(row.radio.connectionLabel).lineLimit(1).foregroundStyle(.secondary)
                        } else {
                            Text("No nearby reading").foregroundStyle(.secondary)
                        }
                    }.font(.callout.monospacedDigit())
                    AlignedGraphs(trace: trace, level: monitor.level, cursor: cursor, hover: { hover = $0 },
                                  select: pick, includeTraffic: local,
                                  includeCPU: local && (activityCount > 0 || details?.selection.kind == .topCPU), dense: true,
                                  trafficOff: local && !monitor.trafficEnabled)
                        .padding(9)
                        .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    HStack(spacing: 8) {
                        Label(row?.displays?.description ?? "Display unavailable", systemImage: "display")
                        if let power = row?.activity?.power { Text(power) }
                        Spacer(minLength: 0)
                        if let sample = row {
                            Text("Sample " + stamp(sample.time))
                                .help("Graphs show the closest recorded sample. Events use their own timestamps.")
                        }
                    }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Picker("Review", selection: $pane) {
                        ForEach(Pane.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                    ScrollViewReader { list in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 7) {
                                switch pane {
                                case .events:
                                    eventList(evidence.events, trace: trace)
                                case .devices:
                                    eventList(evidence.events.filter(\.isPeripheral), trace: trace)
                                case .apps:
                                    appList(evidence, trace: trace, row: row)
                                case .readings:
                                    samples(trace)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 3)
                        }
                        .onChange(of: selected, initial: true) {
                            // Follow deliberate selections, never transient pointer movement.
                            guard details != nil else { return }
                            if pane == .readings, let sample = trace.nearest(to: selected) {
                                list.scrollTo(sample.id, anchor: .center)
                            } else if pane == .events || pane == .devices {
                                let i = evidence.events.lowerBound(selected, by: \.time)
                                guard i < evidence.events.count, evidence.events[i].time == selected else { return }
                                if let event = evidence.events[i...].prefix(while: { $0.time == selected })
                                    .first(where: { pane == .events || $0.isPeripheral }) {
                                    list.scrollTo(event.id, anchor: .center)
                                }
                            }
                        }
                    }
                    .id(pane.rawValue + center.description + (details == nil ? "point" : "range"))
                    if !local {
                        note("CSV files omit apps, process names, traffic and accessory activity. Display changes remain visible.")
                    } else if activityCount < evidence.samples.count {
                        note("App and device data covers \(activityCount) of \(evidence.samples.count) readings.")
                        if !monitor.recordActivity {
                            Toggle("Record app, process and device activity", isOn: $monitor.recordActivity)
                                .controlSize(.small).font(.caption)
                        }
                    }
                }.frame(width: 292)
            }
            Divider()
            HStack(spacing: 10) {
                if local, let range, range.contains(selected) {
                    FlagTimeButton(flags: monitor.flags, moment: selected)
                }
                ReadingKey()
                if details == nil {
                    Text("Click to align").font(.caption).foregroundStyle(.secondary)
                        .help("Select an event or graph point to align the readings.")
                }
                Spacer(minLength: 4)
                if let details {
                    Button { comparingAt = details.suggestedSplit(at: selection) } label: {
                        Label("Compare", systemImage: "arrow.left.arrow.right")
                    }
                    .help("Compare before and after a change within the selected range")
                    Button("Inspect 15 seconds") { move(0, from: selected) }
                        .disabled(range == nil)
                } else {
                    Button("Center here") { move(0, from: selected) }.disabled(selected == center)
                }
                Button("Show on chart") {
                    dismiss()
                    reveal(selected)
                }.disabled(range?.contains(selected) != true)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(17)
        .onExitCommand { dismiss() }
    }

    private func backToRange() {
        let date = selected
        anchor = nil
        selection = interval?.selection.window.contains(date) == true ? date : nil
        hover = nil
    }

    private func move(_ step: TimeInterval, from date: Date? = nil) {
        anchor = (date ?? center).addingTimeInterval(step)
        selection = nil
        hover = nil
    }

    private func pick(_ date: Date) {
        selection = date
        hover = nil
    }

    private func stamp(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().second())
    }

    private func countLabel(_ count: Int) -> String {
        guard count > 0 else { return "No samples" }
        let samples = count == 1 ? "1 sample" : "\(count) samples"
        guard let details else { return count == 1 ? "1 reading" : "\(count) readings" }
        let n = details.validCount
        if details.selection.kind == .router {
            return (n == 1 ? "1 reply" : "\(n) replies") + " · " + samples
        }
        if n == count { return count == 1 ? "1 reading" : "\(count) readings" }
        return (n == 1 ? "1 reading" : "\(n) readings") + " · " + samples
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func radio(_ sample: Sample) -> String {
        let signal = sample.radio.validSignal.map(String.init) ?? "—"
        let noise = sample.radio.validNoise.map(String.init) ?? "—"
        let gap = sample.radio.clarity.map(String.init) ?? "—"
        return "Noise \(noise) · Signal \(signal) dBm · Clarity \(gap) dB"
    }

    @ViewBuilder private func eventList(_ changes: [MomentEvidence.Event], trace: Timeline) -> some View {
        if changes.isEmpty {
            note(pane == .devices ? "No device changes recorded in this interval." :
                    "No events recorded in this interval. Open Readings for individual samples.")
        }
        ForEach(changes) { event in
            HStack(spacing: 5) {
                Button { pick(event.time) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: event.symbol).foregroundStyle(event.isPeripheral ? Color.purple : TraceInk.delay)
                                .frame(width: 15)
                            Text(stamp(event.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(offset(event.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Text(event.title).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        if let sample = trace.nearest(to: event.time) {
                            note(radio(sample))
                        } else { note("No nearby Wi-Fi reading") }
                    }
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(event.time == selected ? TraceInk.delay.opacity(0.13) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                if details != nil, event.isPeripheral || event.kind == .marker {
                    Button { comparingAt = event.time } label: { Image(systemName: "arrow.left.arrow.right") }
                        .buttonStyle(.borderless)
                        .help("Compare before and after this event in the selected range")
                        .accessibilityLabel("Compare before and after \(event.title)")
                } else if event.isPeripheral {
                    CompareChangeButton(monitor: monitor, time: event.time)
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                } else if local, let app = event.app {
                    Button {
                        monitor.appFocus = app
                        monitor.investigation = .apps
                        dismiss()
                    } label: { Image(systemName: "arrow.up.forward.square") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Find \(app) in Apps").help("Find \(app) in Apps")
                }
            }
            .overlay(alignment: .bottom) { Divider() }
        }
    }

    private func offset(_ date: Date) -> String {
        if let details {
            let elapsed = date.timeIntervalSince(details.evidence.start)
            return "+" + Duration.seconds(elapsed).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
        }
        let delta = date.timeIntervalSince(center)
        if abs(delta) < 0.05 { return "At center" }
        return abs(delta).formatted(.number.precision(.fractionLength(1))) + " s " + (delta < 0 ? "before" : "after")
    }

    @ViewBuilder private func appList(_ evidence: MomentEvidence, trace: Timeline, row: Sample?) -> some View {
        let leaders = row?.activity?.workload?.leaders ?? []
        Text("CPU at selection").font(.headline)
        if leaders.isEmpty {
            note("No process readings at this point.")
        } else {
            // CPU ranks and activity events both use integer IDs. Give the
            // short list of ranks its own parent in the scrolling list.
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(leaders.enumerated()), id: \.offset) { _, process in
                    HStack {
                        Text(process.name).lineLimit(2)
                        Spacer()
                        Text("\(Int(process.percent.rounded()))%").monospacedDigit()
                    }.font(.callout)
                }
            }
            note("100% is one CPU core. The busiest process can change at each sample.")
        }
        Divider()
        Text(details == nil ? "App events in 15 seconds" : "App events in range").font(.headline)
        let apps = evidence.events.filter { $0.app != nil }
        if apps.isEmpty {
            note("No app events recorded in this window. Short processes may be missed.")
        } else {
            eventList(apps, trace: trace)
        }
    }

    @ViewBuilder private func samples(_ trace: Timeline) -> some View {
        if trace.rows.isEmpty { note("No samples in this interval. Use the arrows to move to a neighboring window.") }
        let currentID = trace.nearest(to: selected)?.id
        ForEach(trace.rows) { sample in
            Button { pick(sample.time) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(stamp(sample.time)).fontWeight(.medium)
                        Spacer()
                        if let grade = TraceKind.router.grade(for: sample) {
                            ReadingMark(tone: grade.tone)
                        }
                        Text("Router " + sample.delayDescription)
                    }.font(.callout.monospacedDigit())
                    HStack(spacing: 8) {
                        ForEach([TraceKind.noise, .signal, .clarity], id: \.self) { kind in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind == .noise ? "Noise" : kind == .signal ? "Signal" : "Clarity")
                                    .foregroundStyle(.secondary)
                                GradedValue(kind: kind, value: kind.value(sample))
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.font(.caption).minimumScaleFactor(0.85)
                    if let kind = details?.selection.kind, kind.traffic || kind == .transmit {
                        let reading = kind.reading(sample)
                        note(kind.title + " · " + reading.number + " " + reading.unit)
                    }
                    if let load = sample.activity?.workload?.cpuLabel { note("Top CPU · " + load) }
                }
                .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                .background(currentID == sample.id ? TraceInk.delay.opacity(0.13) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .overlay(alignment: .bottom) { Divider() }
        }
    }
}
