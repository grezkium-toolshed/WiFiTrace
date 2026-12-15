import SwiftUI

struct Clues: View {
    @Bindable var monitor: Monitor
    let sidebar: Bool
    let inspect: (Date) -> Void
    private func dismiss() { monitor.investigation = nil }
    @State private var report: Analysis?
    @State private var version = 0
    @State private var capturedVersion = -1
    @State private var captured = [Sample]()
    @State private var lookBack = 20
    private var pane: InvestigationPane {
        get { monitor.investigation ?? .apps }
        nonmutating set { monitor.investigation = newValue }
    }
    @State private var filter = 0
    @State private var query = ""
    @State private var showStarts = false
    @State private var devicesOnly = false
    @State private var refreshing = false
    @State private var how = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: pane.symbol).font(.title2).foregroundStyle(TraceInk.radio)
                Text(pane.rawValue).font(.system(size: 19, weight: .semibold))
                Spacer()
                Button { how.toggle() } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.plain).help("How incidents are flagged")
                    .popover(isPresented: $how) { help }
                if monitor.reviewName == nil {
                    Button { version += 1 } label: { Image(systemName: "arrow.clockwise") }
                        .help("Refresh this snapshot").disabled(refreshing)
                }
                Button { dismiss() } label: { Label("Back to chart", systemImage: "chart.xyaxis.line") }
            }
            if let report {
                if let first = report.first, let last = report.last {
                    HStack {
                        Text(monitor.reviewName == nil ? "Local history" : "Recording")
                            .fontWeight(.medium)
                        Text(Self.stamp(first) + " – " + Self.stamp(last))
                        Spacer()
                        if refreshing { ProgressView().controlSize(.small) }
                        else { Text(autoUpdate ? "Auto-updating" : "Snapshot") }
                    }.font(.caption).foregroundStyle(.secondary)
                }
                if !sidebar {
                    Picker("View", selection: Binding(get: { pane }, set: { pane = $0 })) {
                        Text("Apps").tag(InvestigationPane.apps)
                        Text("Timings").tag(InvestigationPane.timings)
                        Text("Incidents · \(report.incidents.count)").tag(InvestigationPane.incidents)
                        Text("Activity · \(report.events.count)").tag(InvestigationPane.activity)
                    }.pickerStyle(.segmented).labelsHidden()
                }
                switch pane {
                case .apps:
                    AppsView(monitor: monitor, report: report, inspect: inspect)
                case .timings:
                    PatternView(monitor: monitor, report: report.pattern, updates: report.updateSchedule,
                                incidents: report.incidents, apps: report.apps,
                                live: autoUpdate && monitor.probeEnabled, inspect: inspect)
                case .activity: activity(report)
                case .incidents: incidents(report)
                }
            } else {
                Spacer()
                ProgressView("Comparing readings…")
                Spacer()
            }
            Divider()
            Text("Timing is a clue. A nearby event alone cannot establish what caused a change.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { dismiss() }
        .task(id: [version, lookBack, refreshTick]) {
            refreshing = true
            if capturedVersion != version || autoUpdate {
                captured = monitor.snapshot()
                capturedVersion = version
            }
            let rows = captured, seconds = lookBack
            let next = await Task.detached(priority: .userInitiated) { Analysis(rows, lookBack: seconds) }.value
            if !Task.isCancelled {
                report = next
                refreshing = false
            }
        }
    }

    private var autoUpdate: Bool {
        (pane == .apps || pane == .timings) && monitor.reviewName == nil && monitor.running
    }

    private var refreshTick: Int {
        guard autoUpdate, let time = monitor.latest?.time else { return -1 }
        return Int(time.timeIntervalSinceReferenceDate / 15)
    }

    private static func stamp(_ time: Date) -> String {
        time.formatted(.dateTime.day().month(.abbreviated).hour().minute().second())
    }

    private func incidents(_ report: Analysis) -> some View {
        let cases = report.incidents.filter {
            switch filter {
            case 1: $0.kind == .delay || $0.kind == .offline
            case 2: $0.kind == .louder || $0.kind == .quieter
            case 3: $0.kind == .mark
            default: true
            }
        }
        return VStack(spacing: 10) {
            HStack {
                Text("Look back").font(.caption).foregroundStyle(.secondary)
                Picker("Look back", selection: $lookBack) {
                    ForEach([10, 20, 30, 60], id: \.self) { Text("\($0) s").tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 188)
                    .help("Compare different time windows before the same incidents")
                Spacer()
                Picker("Show", selection: $filter) {
                    Text("All incidents").tag(0)
                    Text("Stalls & disconnects").tag(1)
                    Text("Noise changes").tag(2)
                    Text("Markers").tag(3)
                }.labelsHidden().frame(width: 175).controlSize(.small)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let pattern = report.pattern, filter == 0 || filter == 1 {
                        Button { pane = .timings } label: {
                            Label("Review \(pattern.rhythm.interval) pattern in Timings", systemImage: "repeat")
                        }.buttonStyle(.link)
                    }
                    if !report.repeated.isEmpty && filter == 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Repeated coincidences", systemImage: "link").font(.headline)
                            ForEach(report.repeated, id: \.self) { Text($0).font(.callout) }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .background(TraceInk.delay.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if cases.isEmpty {
                        empty("No matching incidents", "Choose another filter or mark a stutter. A quiet chart cannot rule out issues elsewhere on the connection.")
                    }
                    ForEach(cases) { item in card(item) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
            }.id(filter)
        }
    }

    private func card(_ item: Analysis.Incident) -> some View {
        let sample = item.sample
        let color = item.kind == .quieter ? TraceInk.radio : item.kind == .mark ? Color.orange : TraceInk.warning
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: item.kind.symbol).foregroundStyle(color)
                Text(item.kind.rawValue).font(.headline)
                Text(Self.stamp(item.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                if monitor.reviewName == nil {
                    FlagTimeButton(flags: monitor.flags, moment: item.time)
                }
                jump(item.time)
            }
            Text(item.detail).font(.callout.weight(.medium))
            Text([sample.displays?.description, sample.radio.connectionLabel, sample.activity?.power]
                .compactMap { $0 }.joined(separator: "  ·  "))
                .font(.caption).foregroundStyle(.secondary)
            if !item.nearby.isEmpty {
                Divider()
                ForEach(Array(item.closestEvents.enumerated()), id: \.offset) { _, event in
                    let delta = Int(event.time.timeIntervalSince(item.time).rounded())
                    HStack(spacing: 6) {
                        Image(systemName: event.symbol).frame(width: 15).foregroundStyle(TraceInk.delay)
                        Text(event.description).lineLimit(2)
                        Spacer()
                        Text(delta == 0 ? "At onset" : delta < 0 ? "\(abs(delta)) s before" : "\(delta) s after")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }.font(.callout)
                }
                if item.nearby.count > 5 {
                    Text("\(item.nearby.count - 5) more in Activity").font(.caption).foregroundStyle(.secondary)
                }
            } else if item.launches.isEmpty {
                Text(sample.activity == nil ? "No app or device data for this reading." : "No nearby changes recorded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !item.launches.isEmpty {
                DisclosureGroup("Process starts in the preceding 5 s · \(item.launches.count)") {
                    ForEach(item.launches.indices, id: \.self) { i in
                        let event = item.launches[i]
                        HStack(alignment: .firstTextBaseline) {
                            Text(event.label).textSelection(.enabled)
                            Spacer()
                            Text("\(item.time.timeIntervalSince(event.time), specifier: "%.1f") s before")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }.font(.callout)
            }
            if !item.load.isEmpty {
                Divider()
                ForEach(item.load, id: \.self) { Text($0).font(.caption.monospacedDigit()) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(0.08)))
    }

    private func activity(_ report: Analysis) -> some View {
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                TextField(showStarts ? "Filter by process or parent" : "Filter by app, device or change", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("Activity type", selection: Binding(get: { devicesOnly ? 2 : showStarts ? 1 : 0 }, set: {
                    showStarts = $0 == 1
                    devicesOnly = $0 == 2
                })) {
                    Text("Events").tag(0)
                    Text("Devices").tag(2)
                    Text("Starts").tag(1)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 212)
            }
            if !report.hasActivity {
                Text("App and device activity was unavailable. Display and Wi-Fi changes and markers are still visible.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if devicesOnly {
                Text("Display, USB, Bluetooth input, audio route, volume and power changes. One dock can generate several events.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showStarts {
                processList(report.processStarts)
            } else {
                changes(devicesOnly ? report.events.filter(\.isPeripheral) : report.events)
            }
        }
    }

    private func processList(_ starts: [ProcessEvent]) -> some View {
        let visible = query.isEmpty ? starts : starts.filter { $0.label.localizedCaseInsensitiveContains(query) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Parent → process · macOS may shorten names or miss short launches.")
                    .font(.caption).foregroundStyle(.secondary)
                if visible.isEmpty { empty("No matching process starts", "Try a shorter name or refresh this snapshot.") }
                ForEach(visible.indices, id: \.self) { i in
                    let event = visible[i]
                    HStack(spacing: 9) {
                        Text(event.label).lineLimit(2).textSelection(.enabled)
                        Spacer()
                        Text(Self.stamp(event.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        jump(event.time)
                    }.padding(.vertical, 9)
                    Divider()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 5)
        }.id(query)
    }

    private func changes(_ events: [ActivityEvent]) -> some View {
        let visible = query.isEmpty ? events : events.filter { $0.description.localizedCaseInsensitiveContains(query) }
        return ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if visible.isEmpty { empty("No matching events", "App, device, power and Wi-Fi changes appear here when available.") }
                    ForEach(Array(visible.enumerated()), id: \.offset) { _, event in
                        HStack(spacing: 9) {
                            Image(systemName: event.symbol).frame(width: 17).foregroundStyle(TraceInk.delay)
                            Text(event.description).lineLimit(2)
                            Spacer()
                            Text(Self.stamp(event.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            if event.isPeripheral || event.kind == .marker {
                                CompareChangeButton(monitor: monitor, time: event.time).labelStyle(.titleOnly)
                            }
                            jump(event.time)
                        }.padding(.vertical, 9)
                        Divider()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 5)
        }.id(query)
    }

    private func empty(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(12)
    }

    private func jump(_ date: Date) -> some View {
        Button("Inspect 15s") { inspect(date) }.controlSize(.small)
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How clues are selected").font(.headline)
            Text("Noise must move by at least 8 dB for two readings after three stable readings. A fall means a quieter channel.")
            Text("Apps groups helpers by their observed parent. Flag a lead to keep it at the top. Flag a time to find it again in Timings while it is in local history.")
            Text("A router stall needs a timeout, a reply of 500 ms or longer, or two replies of at least 200 ms close together. Timings uses three regularly spaced stalls to predict later ones and compares periods in between.")
            Text("Look back sets the time window before each incident. Cards also include the following 10 seconds. Only changes at or before onset count toward repeated coincidences.")
            Text("CPU and Wi-Fi figures are peaks during the incident. Earlier values cover the look-back window. 100% CPU equals one core. Traffic is for the whole Wi-Fi interface.")
            Text("Repeated app and device events use only incidents with activity data beforehand. The most recent incident may still be developing. Refresh the snapshot to include later readings.")
        }.font(.callout).padding(16).frame(width: 350).fixedSize(horizontal: false, vertical: true)
    }
}
