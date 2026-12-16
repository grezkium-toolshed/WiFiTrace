import SwiftUI

struct MenuPreferences: View {
    @Bindable var monitor: Monitor
    var body: some View {
        Picker("Menu bar reading", selection: $monitor.menuMetric) {
            ForEach(MenuMetric.allCases) { Text($0.rawValue).tag($0) }
        }
        Toggle("Open dashboard on click", isOn: $monitor.directDashboard)
    }
}

struct SupportLink: View {
    var body: some View {
        if let page = URL(string: "https://buymeacoffee.com/Grezak") {
            Link(destination: page) {
                Label("Buy Me a Coffee", systemImage: "cup.and.saucer")
            }
            .help("Support WiFiTrace at buymeacoffee.com in your browser")
        }
    }
}

/// A live reading stays independent of the full window's time range and CSV.
struct QuickPanel: View {
    @Bindable var monitor: Monitor
    let open: (LiveModule, InvestigationPane?) -> Void
    @State private var section = LiveModule.overview
    @State private var brush: GraphBrush?

    var body: some View {
        let rows = monitor.recentSamples()
        let trace = brush?.timeline ?? Timeline(rows, end: rows.last?.time ?? Date(), fixedRange: true)
        VStack(alignment: .leading, spacing: 12) {
            header
            UpdateNotice(compact: true)
            Picker("Live module", selection: $section) {
                ForEach([LiveModule.overview, .radio, .traffic]) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if monitor.reviewName != nil {
                Label("Live readings · CSV review is open separately", systemImage: "doc.text")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Group {
                switch section {
                case .overview, .all: overview(trace)
                case .radio: radio(trace)
                case .traffic: traffic(trace)
                }
            }
            Divider()
            HStack(spacing: 6) {
                jump("Apps", icon: "square.stack.3d.up", pane: .apps)
                jump("Timings", icon: "clock", pane: .timings)
                Spacer(minLength: 3)
                if monitor.reviewName == nil {
                    Button { open(section, nil) } label: { Image(systemName: section.symbol) }
                        .help("Open \(section.rawValue)").accessibilityLabel("Open \(section.rawValue)")
                }
                Button { open(.all, nil) } label: {
                    Label(monitor.reviewName == nil ? "Dashboard" : "Back to review", systemImage: "arrow.up.forward.square")
                }
                .help(monitor.reviewName == nil ? "Open All graphs" : "Return to the open recording")
            }.controlSize(.small)
        }
        .font(.callout)
        .padding(16).frame(width: 368)
        .monospacedDigit()
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(TraceInk.radio)
            Text("WiFiTrace").font(.system(size: 16, weight: .semibold))
            Spacer()
            Circle().fill(monitor.running ? TraceInk.radio : Color.secondary).frame(width: 6, height: 6)
            Text(monitor.paused ? "Paused" : monitor.sleeping ? "Asleep" : monitor.running ? "Live" : "Starting")
                .font(.caption).foregroundStyle(.secondary)
            Button { monitor.mark() } label: {
                Image(systemName: monitor.wantsMarker ? "flag.fill" : "flag")
            }.buttonStyle(.borderless).help("Mark the next reading").accessibilityLabel("Mark next reading")
                .disabled(!monitor.running || monitor.wantsMarker || monitor.reviewName != nil)
            Button { monitor.pauseOrResume() } label: {
                Image(systemName: monitor.paused ? "play.fill" : "pause.fill")
            }.buttonStyle(.borderless).help(monitor.paused ? "Resume sampling" : "Pause sampling")
                .accessibilityLabel(monitor.paused ? "Resume sampling" : "Pause sampling")
            Menu {
                MenuPreferences(monitor: monitor)
                Divider()
                Toggle("Measure router delay", isOn: $monitor.probeEnabled)
                Toggle("Measure Wi-Fi traffic", isOn: $monitor.trafficEnabled)
                Toggle("Record app, process and device activity", isOn: $monitor.recordActivity)
                Divider()
                UpdateMenuItems()
                SupportLink()
                Divider()
                Button("Quit WiFiTrace") { monitor.quitApplication() }
            } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Menu bar settings").help("Menu bar and sampling settings")
        }
    }

    private func jump(_ name: String, icon: String, pane: InvestigationPane) -> some View {
        Button { open(section, pane) } label: { Label(name, systemImage: icon) }
            .disabled(!monitor.ready || monitor.loadingRecording || monitor.clearing || monitor.reviewName != nil)
    }

    private var ranges: RangeActions? {
        guard monitor.reviewName == nil, !monitor.loadingRecording else { return nil }
        return RangeActions(brush: $brush) { selection in
            guard monitor.reviewName == nil, !monitor.loadingRecording, monitor.ready,
                  !monitor.clearing, monitor.inspection == nil else { return }
            open(.all, nil)
            monitor.inspection = .init(id: selection.center, selection: selection)
        }
    }

    private func inspect(_ date: Date) {
        guard monitor.reviewName == nil, !monitor.loadingRecording, monitor.ready,
              !monitor.clearing, monitor.inspection == nil else { return }
        open(.all, nil)
        monitor.inspection = .init(id: date)
    }

    private func metrics(_ trace: Timeline, _ left: TraceKind, _ right: TraceKind) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 13) {
                metric(left, trace: trace)
                Divider().frame(height: 95)
                metric(right, trace: trace)
            }
            HStack {
                if let selection = brush?.selection {
                    Text(selection.timeLabel)
                    Spacer()
                    Text(selection.durationLabel).fontWeight(.semibold)
                } else {
                    Text("5 minutes ago")
                    Spacer()
                    Text(monitor.paused ? "Paused" : "Latest")
                }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func metric(_ kind: TraceKind, trace: Timeline) -> some View {
        let value = kind.reading(trace.rows.last)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Label(kind.title, systemImage: kind.symbol)
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 0)
            }.lineLimit(1).minimumScaleFactor(0.85)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.number).font(.system(size: 24, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(value.unit).foregroundStyle(.secondary).font(.caption)
                Spacer(minLength: 0)
                ReadingLabel(kind: kind, sample: trace.rows.last)
            }.lineLimit(1).minimumScaleFactor(0.85)
            if let metric = kind.radioMetric {
                Text(metric.direction).font(.caption).foregroundStyle(.secondary).help(metric.explanation)
            } else if kind == .router {
                Text("Lower is faster").font(.caption).foregroundStyle(.secondary)
            } else if kind == .transmit {
                Text("Local link speed").font(.caption).foregroundStyle(.secondary)
            }
            TracePlot(timeline: trace, kind: kind, level: monitor.level, cursor: nil,
                      hover: { _ in }, select: inspect, compact: true,
                      missing: kind.traffic && !monitor.trafficEnabled ? "Traffic off" : nil, ranges: ranges)
                .frame(height: 48)
                .disabled(monitor.reviewName != nil)
                .help(monitor.reviewName == nil ? "Click for 15 seconds or drag to select a range" : "A CSV is open in the dashboard")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func overview(_ trace: Timeline) -> some View {
        let summary = Summary(trace.rows)
        return VStack(alignment: .leading, spacing: 10) {
            metrics(trace, .noise, .router)
            Divider()
            HStack {
                Text("Router replies").font(.headline)
                Spacer()
                if summary.attempts > 0 {
                    Text("\(summary.attempts - summary.timeoutCount) of \(summary.attempts)")
                } else {
                    Text(monitor.probeEnabled ? "No checks" : "Off").foregroundStyle(.secondary)
                }
            }
            ReplyHistory(rows: trace.rows, start: trace.start, end: trace.end, count: 60).frame(height: 23)
                .overlay {
                    GeometryReader { geo in
                        Color.clear.modifier(GraphInteraction(timeline: trace, kind: .router, leading: 0,
                                                              width: max(1, geo.size.width), ranges: ranges) { point in
                            let fraction = min(1, max(0, point.x / max(1, geo.size.width)))
                            let column = min(59, Int(fraction * 60))
                            let date = trace.start.addingTimeInterval((Double(column) + 0.5) * 5)
                            inspect(date)
                        })
                    }
                }
                .disabled(monitor.reviewName != nil)
                .help("Click a router check for 15 seconds or drag to select a range")
            HStack {
                Text(summary.p95.map { "95% within " + Sample.ms($0, summary: true) + " ms" } ?? "No reply times")
                    .help("About 95 in 100 router replies arrived within this time. Lower is faster.")
                Spacer()
                Text("\(summary.timeoutCount) " + (summary.timeoutCount == 1 ? "timeout" : "timeouts"))
                    .foregroundStyle(summary.timeoutCount > 0 ? Color.red : Color.secondary)
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            if let pattern = monitor.nextRhythm, pattern.next != nil, monitor.running {
                Button { open(.overview, .timings) } label: {
                    HStack {
                        Image(systemName: "repeat").foregroundStyle(TraceInk.delay)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(monitor.pattern?.rhythm.next == nil ? "Wi-Fi updates every \(pattern.interval)" :
                                 pattern.supported ? "Stalls about every \(pattern.interval)" : "Possible \(pattern.interval) pattern")
                                .font(.callout.weight(.semibold))
                            if let next = pattern.next {
                                Text("Watch around \(next.formatted(.dateTime.hour().minute().second()))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(monitor.reviewName != nil || monitor.loadingRecording)
            } else {
                info("Wi-Fi", trace.rows.last?.radio.connectionLabel ?? "Waiting for a reading")
                info("Display", trace.rows.last?.displays?.description ?? "—")
            }
        }
    }

    private func radio(_ trace: Timeline) -> some View {
        let row = trace.rows.last
        return VStack(alignment: .leading, spacing: 9) {
            metrics(trace, .noise, .transmit)
            Divider()
            info("Connection", row?.radio.connectionLabel ?? "—")
            ForEach([TraceKind.signal, .clarity], id: \.self) { kind in
                HStack(spacing: 6) {
                    Text(kind.title)
                    Text(kind.radioMetric?.direction ?? "").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    let value = kind.reading(row)
                    Text(value.number + " " + value.unit)
                    ReadingLabel(kind: kind, sample: row)
                }.lineLimit(1).minimumScaleFactor(0.88).help(kind.explanation)
            }
            info("Noise guide", "\(monitor.level) dBm")
            info("Display", row?.displays?.description ?? "—")
            info("Result updates", monitor.recordActivity && row?.activity?.evidence?.updates != nil ?
                 String(trace.rows.reduce(0) { $0 + ($1.activity?.evidence?.updates?.count ?? 0) }) : "—")
        }
    }

    private func traffic(_ trace: Timeline) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            metrics(trace, .download, .upload)
            if !monitor.trafficEnabled {
                Toggle("Measure Wi-Fi traffic", isOn: $monitor.trafficEnabled)
            }
            Divider()
            if monitor.recordActivity {
                Text("Top CPU processes").font(.headline)
                let leaders = trace.rows.last?.activity?.workload?.leaders ?? []
                if leaders.isEmpty {
                    Text("No process readings available").foregroundStyle(.secondary)
                }
                ForEach(Array(leaders.enumerated()), id: \.offset) { _, process in
                    info(process.name, "\(Int(process.percent.rounded()))%")
                }
                Text("100% CPU equals one core. Traffic is for all apps combined.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Toggle("Record app, process and device activity", isOn: $monitor.recordActivity)
                Text("Turn this on to see process names, CPU use and device changes in local history.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1).fontWeight(.medium)
        }
    }
}
