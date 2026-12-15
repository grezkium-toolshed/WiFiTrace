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

/// A live reading stays independent of the full window's time range and CSV.
struct QuickPanel: View {
    @Bindable var monitor: Monitor
    let open: (LiveModule, InvestigationPane?) -> Void
    @State private var section = LiveModule.overview

    var body: some View {
        let rows = monitor.recentSamples()
        let trace = Timeline(rows, end: rows.last?.time ?? Date(), fixedRange: true)
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("Live module", selection: $section) {
                ForEach(LiveModule.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if monitor.reviewName != nil {
                Label("Live readings · CSV review is open separately", systemImage: "doc.text")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Group {
                switch section {
                case .overview: overview(trace)
                case .radio: radio(trace)
                case .traffic: traffic(trace)
                }
            }
            Divider()
            HStack(spacing: 10) {
                jump("Apps", icon: "square.stack.3d.up", pane: .apps)
                jump("Timings", icon: "clock", pane: .timings)
                Spacer(minLength: 3)
                Button { open(section, nil) } label: {
                    Label("Dashboard", systemImage: "arrow.up.forward.square")
                }
                .help("Open the full window")
            }.controlSize(.regular)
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
                Toggle("Record local activity", isOn: $monitor.recordActivity)
                Divider()
                Button("Quit WiFiTrace") { NSApp.terminate(nil) }
            } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Menu bar settings").help("Menu bar and sampling settings")
        }
    }

    private func jump(_ name: String, icon: String, pane: InvestigationPane) -> some View {
        Button { open(section, pane) } label: { Label(name, systemImage: icon) }
            .disabled(!monitor.ready || monitor.loadingRecording || monitor.clearing || monitor.reviewName != nil)
    }

    private func metrics(_ trace: Timeline, _ left: TraceKind, _ right: TraceKind) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 13) {
                metric(left, trace: trace)
                Divider().frame(height: 95)
                metric(right, trace: trace)
            }
            HStack {
                Text("5 minutes ago")
                Spacer()
                Text(monitor.paused ? "Paused" : "Latest")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func metric(_ kind: TraceKind, trace: Timeline) -> some View {
        let value = kind.reading(trace.rows.last)
        return VStack(alignment: .leading, spacing: 4) {
            Label(kind.title, systemImage: kind.symbol).foregroundStyle(kind.color)
                .font(.callout.weight(.medium))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.number).font(.system(size: 24, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(value.unit).foregroundStyle(.secondary).font(.caption)
            }
            TracePlot(timeline: trace, kind: kind, level: monitor.level, cursor: nil,
                      hover: { _ in }, select: { _ in open(section, nil) }, compact: true)
                .frame(height: 48)
                .help("Open the full history")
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
                    Text(monitor.probeEnabled ? "No usable route" : "Off").foregroundStyle(.secondary)
                }
            }
            ReplyHistory(rows: trace.rows, start: trace.start, end: trace.end, count: 60).frame(height: 23)
            HStack {
                Text("p95 " + (summary.p95.map { Sample.ms($0) + " ms" } ?? "—"))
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
                }.buttonStyle(.plain).disabled(monitor.reviewName != nil)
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
            info("Signal strength", row?.radio.signal.map { "\($0) dBm" } ?? "Unavailable")
            info("Noise guide", "\(monitor.level) dBm")
            info("Display", row?.displays?.description ?? "—")
            info("Result updates", monitor.recordActivity && row?.activity?.evidence?.updates != nil ?
                 String(trace.rows.reduce(0) { $0 + ($1.activity?.evidence?.updates?.count ?? 0) }) : "—")
        }
    }

    @ViewBuilder private func traffic(_ trace: Timeline) -> some View {
        if monitor.recordActivity {
            VStack(alignment: .leading, spacing: 9) {
                metrics(trace, .download, .upload)
                Divider()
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
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Label("Local activity is off", systemImage: "lock").font(.headline)
                Text("Turn it on to see Wi-Fi traffic, busy processes and app starts. These readings stay in local history for up to a day.")
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Record local activity", isOn: $monitor.recordActivity)
            }.frame(height: 220)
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
