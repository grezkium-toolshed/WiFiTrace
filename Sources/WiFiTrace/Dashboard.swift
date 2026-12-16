import SwiftUI

struct Dashboard: View {
    @Bindable var monitor: Monitor
    @State private var hovered: Date?
    @State private var selected: Date?
    @State private var brush: GraphBrush?
    @State private var showEvents = false
    @State private var showGuide = false
    @State private var radioTrace = TraceKind.noise
    @State private var comparing = false
    @State private var summaryText: String?
    private var firstTrace: TraceKind {
        switch monitor.module {
        case .overview, .all: .noise
        case .radio: radioTrace
        case .traffic: .download
        }
    }
    private var secondTrace: TraceKind {
        switch monitor.module {
        case .overview, .all: .router
        case .radio: .transmit
        case .traffic: .upload
        }
    }
    private var trace: Timeline { brush?.timeline ?? monitor.timeline }
    private var cursor: Date? { brush == nil ? selected ?? hovered : nil }
    private var displayed: Sample? {
        if let cursor { return trace.nearest(to: cursor) }
        return trace.rows.last
    }

    var body: some View {
        GeometryReader { geo in
            let sidebar = geo.size.width >= 775
            HStack(spacing: 0) {
                if sidebar {
                    WorkspaceSidebar(monitor: monitor)
                    Divider()
                }
                if monitor.investigation != nil {
                    Clues(monitor: monitor, sidebar: sidebar, inspect: inspect)
                } else {
                    history(sidebar: sidebar)
                }
            }
        }
        .id(monitor.sourceID)
        .safeAreaInset(edge: .top, spacing: 0) { UpdateNotice() }
        .disabled(monitor.loadingRecording)
        .onChange(of: monitor.span) { clearIfOutside() }
        .onChange(of: monitor.inspectingUntil) { clearIfOutside() }
        .onChange(of: monitor.sourceID) {
            clearCursor()
            brush = nil
            comparing = false
            summaryText = nil
            showEvents = false
        }
        .onChange(of: monitor.inspection?.id) { _, time in
            if let time, monitor.investigation == nil {
                if monitor.inspection?.selection == nil { selected = time }
                hovered = nil
            }
        }
        .sheet(item: $monitor.inspection) { target in
            InspectionSheet(monitor: monitor, target: target) { date in
                if monitor.investigation != nil { monitor.show(.all) }
                monitor.focus(date)
                selected = date
                hovered = nil
            }
        }
        .sheet(isPresented: $comparing) { ComparisonView(monitor: monitor) }
        .sheet(isPresented: Binding(get: { summaryText != nil }, set: { if !$0 { summaryText = nil } })) {
            if let summaryText { CheckSummaryView(text: summaryText) }
        }
        .onChange(of: trace.start) {
            if let selected, selected < trace.start || selected > trace.end { clearCursor() }
        }
    }

    private func history(sidebar: Bool) -> some View {
        VStack(spacing: 0) {
            controls(sidebar: sidebar)
                .padding(.bottom, 11)
            if let name = monitor.reviewName {
                HStack(spacing: 7) {
                    Image(systemName: "doc.text")
                    Text(name).lineLimit(1).truncationMode(.middle).help(name)
                    Spacer()
                    Button("Back to live") { monitor.dismissRecording() }.controlSize(.small)
                }.font(.callout).padding(.bottom, 9)
            }
            if let message = monitor.failure {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                    Text(message).font(.callout)
                    Spacer()
                    Button("Dismiss") { monitor.dismissError() }
                }.foregroundStyle(TraceInk.warning).padding(.bottom, 10)
            }
            selectionBar
                .opacity(brush == nil ? 1 : 0)
                .overlay {
                    if let selection = brush?.selection {
                        HStack(spacing: 10) {
                            Label(selection.kind.title, systemImage: selection.kind.symbol)
                                .fontWeight(.semibold).foregroundStyle(Color.accentColor)
                            Text(selection.timeLabel).monospacedDigit()
                            Text(selection.durationLabel).fontWeight(.semibold)
                            Spacer(minLength: 0)
                            Text("Release to inspect").foregroundStyle(.secondary)
                        }.font(.callout).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .padding(.bottom, 10)
            if monitor.module != .traffic {
                HStack(spacing: 10) {
                    ReadingKey()
                    Spacer(minLength: 0)
                    Text("Lower noise and delay are better. Higher signal and clarity are better.")
                        .font(.callout).lineLimit(1).minimumScaleFactor(0.85)
                }.padding(.bottom, 9)
            }
            if monitor.module == .all {
                allGraphs
            } else {
                pairedGraphs
            }
            footer.padding(.top, 10)
        }
        .padding(.horizontal, 19).padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .dropDestination(for: URL.self) { urls, _ in
            guard monitor.investigation == nil, let url = urls.first,
                  url.isFileURL, url.pathExtension.lowercased() == "csv" else { return false }
            return monitor.review(url) != nil
        }
        .onExitCommand {
            if brush != nil { brush = nil } else { clearCursor() }
        }
    }

    @ViewBuilder private var pairedGraphs: some View {
        VStack(spacing: 0) {
            sectionHeader(kind: firstTrace)
            plot(firstTrace)
            HStack(spacing: 6) {
                if firstTrace == .noise {
                    Capsule().fill(.purple.opacity(0.7)).frame(width: 14, height: 3)
                    Text("External display active")
                } else if firstTrace == .clarity {
                    Text("Signal above noise · Higher is better")
                } else {
                    Text(firstTrace == .signal ? "Closer to zero is stronger" : "All apps · bytes per second")
                }
                Spacer()
                if trace.events.contains(where: \.isActivity) {
                    Circle().fill(TraceInk.delay).frame(width: 6, height: 6)
                    Text("Activity")
                    Spacer()
                }
                if firstTrace == .noise {
                    Image(systemName: "minus").foregroundStyle(TraceInk.warning)
                    Text("Guide \(monitor.level) dBm")
                } else if firstTrace == .clarity {
                    Image(systemName: "minus").foregroundStyle(TraceInk.warning)
                    Text("Call guide 25 dB")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.leading, 38).padding(.trailing, 9).padding(.top, 6)
            Divider().padding(.vertical, 9)
            sectionHeader(kind: secondTrace)
            plot(secondTrace)
            TimeScale(timeline: trace).padding(.top, 3)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.09), lineWidth: 0.8))
        linkStrip.padding(.top, 11)
        if monitor.module != .traffic && monitor.reviewName == nil && (monitor.recordActivity || displayed?.activity != nil) {
            workloadStrip.padding(.top, 6)
        }
        Spacer().frame(height: 11)
        switch monitor.module {
        case .overview, .all: comparison
        case .radio: radioDetails
        case .traffic: processDetails
        }
    }

    @ViewBuilder private var allGraphs: some View {
        let local = monitor.reviewName == nil
        let cpu = local && (monitor.recordActivity || trace.rows.contains { $0.activity?.workload?.cpuPercent != nil })
        AlignedGraphs(trace: trace, level: monitor.level, cursor: cursor, hover: { hovered = $0 },
                      select: inspect, expand: expandGraph, includeTraffic: local,
                      includeCPU: cpu, trafficOff: !monitor.trafficEnabled, actions: graphActions, ranges: rangeActions)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.09), lineWidth: 0.8))
        linkStrip.padding(.top, 9)
        if !local {
            Text("CSV files omit network traffic and process activity.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, 5)
        } else if cpu {
            workloadStrip.padding(.top, 5)
        } else {
            HStack {
                Text("Click for 15 seconds or drag to select a range.")
                Spacer()
                Toggle("Record app, process and device activity", isOn: $monitor.recordActivity)
                    .help("Add process names, CPU and device events to local history.")
            }.font(.caption).foregroundStyle(.secondary).padding(.top, 5)
        }
    }

    private func expandGraph(_ kind: TraceKind) {
        switch kind {
        case .noise, .router: monitor.show(.overview)
        case .signal, .clarity:
            radioTrace = kind
            monitor.show(.radio)
        case .transmit: monitor.show(.radio)
        case .download, .upload, .topCPU: monitor.show(.traffic)
        }
    }

    private func inspect(_ moment: Date) {
        guard monitor.ready, !monitor.loadingRecording, !monitor.clearing else { return }
        monitor.inspection = .init(id: moment)
    }

    private var rangeActions: RangeActions {
        RangeActions(brush: $brush) { selection in
            guard monitor.ready, !monitor.loadingRecording, !monitor.clearing else { return }
            monitor.inspection = .init(id: selection.center, selection: selection)
        }
    }

    private var graphActions: TracePlot.Actions {
        TracePlot.Actions(zoom: { date in
            monitor.focus(date)
            selected = date
            hovered = nil
        }, flags: monitor.reviewName == nil ? monitor.flags : nil)
    }

    private var banner: Analysis.Kind? {
        guard monitor.reviewName == nil, !monitor.loadingRecording, monitor.running, monitor.live, selected == nil else { return nil }
        return monitor.recentFlag
    }

    private func controls(sidebar: Bool) -> some View {
        HStack(spacing: 12) {
            if sidebar {
                Image(systemName: monitor.module.symbol).font(.title2.weight(.semibold)).foregroundStyle(TraceInk.radio)
                Text(monitor.module.rawValue).font(.system(size: 19, weight: .semibold))
            } else {
                Picker("Monitor", selection: $monitor.module) {
                    ForEach(LiveModule.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 110)
            }
            HStack(spacing: 5) {
                if let banner {
                    Image(systemName: banner.symbol).foregroundStyle(banner == .quieter ? TraceInk.radio : TraceInk.warning)
                } else {
                    Circle().fill(monitor.reviewName == nil ? (monitor.running ? TraceInk.radio : Color.secondary) : TraceInk.delay)
                        .frame(width: 7, height: 7)
                }
                Text(status)
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer()
            Menu {
                ForEach(InvestigationPane.allCases, id: \.self) { pane in
                    Button("Investigate \(pane.rawValue)…") { monitor.investigation = pane }
                }
                Divider()
                Button("Compare before and after…") { comparing = true }
                Button("Connection summary…") {
                    summaryText = RangeReport(trace).text(for: trace)
                }.disabled(trace.rows.isEmpty)
            } label: {
                Label("Clues", systemImage: "list.bullet.rectangle")
            } primaryAction: {
                monitor.investigation = monitor.reviewName == nil && monitor.recordActivity ? .apps : .timings
            }
            .fixedSize()
            .help("Investigate stalls, compare changes or read a connection summary")
            .disabled(monitor.loadingRecording || monitor.clearing || !monitor.ready)
            Button {
                monitor.mark()
                clearCursor()
            } label: {
                Label(monitor.wantsMarker ? "Marking…" : "Mark", systemImage: "flag")
            }
            .disabled(!monitor.running || monitor.wantsMarker || monitor.reviewName != nil)
            .help("Mark the next sample, for example when a call stutters (⌘M)")
            iconButton(monitor.paused ? "play.fill" : "pause.fill",
                       monitor.paused ? "Resume sampling" : "Pause sampling") {
                clearCursor()
                monitor.pauseOrResume()
            }
            iconButton(monitor.pinWindow ? "pin.fill" : "pin", monitor.pinWindow ? "Unpin window" : "Keep window on top") {
                monitor.pinWindow.toggle()
            }
            Menu {
                Button("Open WiFiTrace CSV…") { monitor.openRecording() }
                    .disabled(monitor.loadingRecording)
                Button("Export this range as CSV…") { monitor.export() }
                    .disabled(!monitor.canExport)
                Divider()
                Button("Quick View") { monitor.showPanel?() }
                MenuPreferences(monitor: monitor)
                Divider()
                Toggle("Measure router delay", isOn: $monitor.probeEnabled)
                Toggle("Measure Wi-Fi traffic", isOn: $monitor.trafficEnabled)
                Toggle("Record local app, process and device activity", isOn: $monitor.recordActivity)
                Toggle("Check Wi-Fi request log after stalls (this session)", isOn: $monitor.checkLogs)
                    .disabled(!monitor.recordActivity || !monitor.probeEnabled)
                Picker("Noise guide", selection: $monitor.level) {
                    ForEach([-90,-85,-80,-75,-70], id: \.self) { Text("\($0) dBm").tag($0) }
                }
                Divider()
                Button("How to read the charts") { showGuide = true }
                UpdateMenuItems()
                SupportLink()
                Divider()
                Button("Clear history…", role: .destructive) { monitor.clear() }
                    .disabled(!monitor.ready || monitor.clearing || monitor.reviewName != nil)
                Divider()
                Button("Quit WiFiTrace") { monitor.quitApplication() }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 17)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Export, settings and quit").accessibilityLabel("Options")
        }
    }

    private var status: String {
        if monitor.loadingRecording { return "Opening…" }
        if monitor.reviewName != nil { return "Review" }
        if monitor.clearing { return "Clearing…" }
        if !monitor.ready { return "Starting" }
        if monitor.paused { return "Paused" }
        if monitor.sleeping { return "Asleep" }
        if let banner { return banner == .offline ? "Wi-Fi lost" : banner.rawValue }
        if !monitor.live || selected != nil { return "Inspecting" }
        if let rhythm = monitor.pattern?.rhythm, rhythm.next != nil {
            return (rhythm.supported ? "Repeats · " : "Possible · ") + rhythm.interval
        }
        return "Live"
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Picker("Range", selection: $monitor.span) {
                ForEach(Span.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(width: 212)
            iconButton("chevron.left", "Earlier readings") { monitor.page(-1) }
                .disabled(!monitor.canLookBack)
            iconButton("chevron.right", "Later readings") { monitor.page(1) }
                .disabled(monitor.live)
            if !monitor.live {
                Button(monitor.reviewName == nil ? "Now" : "End") { clearCursor(); monitor.goLive() }.controlSize(.small)
            }
            Spacer(minLength: 4)
            if monitor.live && selected == nil {
                ViewThatFits(in: .horizontal) {
                    Label("Drag to select a range", systemImage: "arrow.left.and.right")
                    Text("Drag to select")
                    Color.clear.frame(width: 0, height: 1)
                }.font(.caption).foregroundStyle(.secondary).layoutPriority(-1)
            }
            iconButton("magnifyingglass", "Inspect 15 seconds around this reading") {
                if let time = cursor ?? trace.rows.last?.time { inspect(time) }
            }
            .disabled(trace.rows.isEmpty || monitor.loadingRecording)
            if let cursor {
                Text(displayed == nil ? "No reading" : cursor.formatted(.dateTime.hour().minute().second()))
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                if selected != nil { iconButton("xmark.circle.fill", "Return to latest reading") { clearCursor() } }
            } else {
                Text(trace.end.formatted(.dateTime.day().month(.abbreviated).hour().minute().second()))
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Button { showEvents.toggle() } label: {
                Label("\(trace.events.count)", systemImage: "list.bullet")
            }
            .controlSize(.small)
            .help("Display, Wi-Fi and activity changes, router timeouts and markers")
            .popover(isPresented: $showEvents, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Events in this range").font(.headline)
                    if trace.events.isEmpty {
                        Text("Display, Wi-Fi and activity changes, router timeouts and your markers will appear here.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 3) {
                                ForEach(trace.events) { event in
                                    Button {
                                        showEvents = false
                                        inspect(event.time)
                                    } label: {
                                        HStack {
                                            Image(systemName: event.symbol)
                                                .foregroundStyle(event.symbol == "flag.fill" ? Color.orange : event.isTimeout ? .red : event.isActivity ? TraceInk.delay : .purple)
                                                .frame(width: 18)
                                            Text(event.text).lineLimit(2)
                                            Spacer()
                                            Text(event.time.formatted(.dateTime.hour().minute().second()))
                                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        }.padding(.vertical, 5).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.frame(height: min(250, CGFloat(trace.events.count * 35)))
                    }
                }.padding(16).frame(width: 330)
            }
        }
    }

    private func sectionHeader(kind: TraceKind) -> some View {
        let value = kind.reading(displayed)
        return HStack(alignment: .center, spacing: 7) {
            Image(systemName: kind.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(kind.color)
            Text(kind.title).font(.system(size: 14, weight: .semibold))
            if monitor.module == .radio && kind.radioLevel {
                Picker("Radio reading", selection: $radioTrace) {
                    Text("Noise").tag(TraceKind.noise)
                    Text("Signal").tag(TraceKind.signal)
                    Text("Clarity").tag(TraceKind.clarity)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 181).controlSize(.small)
            } else if kind == .noise {
                Text("Lower is better · −95 is quieter than −75").font(.caption).foregroundStyle(.secondary)
            } else if kind == .router {
                Text("Lower is faster").font(.caption).foregroundStyle(.secondary)
            } else if kind == .transmit {
                Text("Mac to Wi-Fi point").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if kind == .router && trace.timeoutCount > 0 {
                let lost = trace.timeoutCount
                Text("▼ \(lost) \(lost == 1 ? "timeout" : "timeouts") in range")
                    .font(.caption).foregroundStyle(.red)
            }
            ReadingLabel(kind: kind, sample: displayed)
                .fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.number).font(.system(size: value.unit.isEmpty ? 17 : 25, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(kind == .router && displayed?.probe == .timeout ? TraceInk.poor : .primary)
                Text(value.unit).font(.callout).foregroundStyle(.secondary)
            }.fixedSize().help(kind.explanation)
        }.padding(.bottom, 5)
    }

    private func plot(_ kind: TraceKind) -> some View {
        let missing: String? = kind.traffic ? (monitor.reviewName != nil ? "CSV files omit traffic" :
            monitor.trafficEnabled ? nil : "Traffic measurement is off") : nil
        return TracePlot(timeline: trace, kind: kind, level: monitor.level, cursor: cursor,
                         hover: { hovered = $0 }, select: inspect, missing: missing,
                         actions: graphActions, ranges: rangeActions)
            .frame(minHeight: 49, maxHeight: .infinity)
            .help("Click to inspect 15 seconds or drag across a time range.")
    }

    private var workloadStrip: some View {
        let activity = displayed?.activity
        let load = activity?.workload
        return HStack(spacing: 10) {
            Label(load?.cpuLabel.map { "Top CPU  " + $0 } ?? (monitor.recordActivity ? "Top CPU  —" : "Activity off"),
                  systemImage: "cpu")
                .lineLimit(1).truncationMode(.middle)
                .help((load?.leaders.map { "\(ActivityEvent.label($0.name))  \(Int($0.percent.rounded()))%" }.joined(separator: "\n") ?? "No process readings") + "\n100% is one CPU core.")
            Spacer(minLength: 0)
            if let power = activity?.power {
                Text(power).lineLimit(1)
            }
            Text("↓ " + Workload.rate(displayed?.receivedPerSecond) + "   ↑ " + Workload.rate(displayed?.sentPerSecond))
                .monospacedDigit().fixedSize()
                .help("Wi-Fi bytes received and sent per second, across the interface.")
        }.font(.caption).foregroundStyle(.secondary)
    }

    private var linkStrip: some View {
        let radio = displayed?.radio
        return HStack(spacing: 8) {
            Label(radio?.connectionLabel ?? "No sample", systemImage: "wifi")
                .lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                Text("Signal " + RadioReading(.signal, radio).number)
                ReadingLabel(kind: .signal, sample: displayed)
            }
            .help(TraceKind.signal.explanation)
            Text("Link " + (radio?.txMbps.map { "\(Int($0.rounded())) Mbps" } ?? "—"))
                .help("Transmit link rate reported by macOS, separate from internet speed.")
            Spacer(minLength: 0)
            Label(displayed?.displays?.description ?? "Unknown", systemImage: "display")
                .help(displayed?.displays?.external.map(\.label).joined(separator: ", ") ?? "No display data")
        }
        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
    }

    private var radioDetails: some View {
        let row = displayed
        let radio = row?.radio
        let margin = radio?.clarity
        let updates = trace.rows.compactMap { $0.activity?.evidence?.updates?.count }
        let changes = trace.rows.compactMap { $0.activity?.evidence?.handoffs?.count }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Wi-Fi details").font(.headline)
                Spacer()
                Text("Clarity (SNR)  " + (margin.map { "\($0) dB" } ?? "—")).monospacedDigit()
                ReadingLabel(kind: .clarity, sample: row)
                Text("·  Higher is better").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Label(updates.isEmpty ? "Wi-Fi results unavailable" : "\(updates.reduce(0, +)) result updates",
                      systemImage: "dot.radiowaves.left.and.right")
                Spacer()
                Label(changes.isEmpty ? "No access-point data" : "\(changes.reduce(0, +)) access-point changes",
                      systemImage: "arrow.triangle.swap")
            }.font(.callout)
            Text("Counts cover this range. One scan can produce several updates. A dash means no reading.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 13))
    }

    private var processDetails: some View {
        let leaders = displayed?.activity?.workload?.leaders ?? []
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Top CPU processes").font(.headline)
                Spacer()
                Text("100% = one core").font(.caption).foregroundStyle(.secondary)
            }
            if leaders.isEmpty {
                if monitor.reviewName == nil && !monitor.recordActivity {
                    HStack {
                        Text("Process and device recording is off.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Record apps, processes and devices") { monitor.recordActivity = true }
                            .controlSize(.small)
                            .help("Record app and process names, CPU use and device changes on this Mac.")
                    }
                } else {
                    Text(monitor.reviewName != nil ? "CSV recordings omit app and traffic activity." :
                         "No readable processes for this sample.").foregroundStyle(.secondary)
                }
            }
            ForEach(Array(leaders.enumerated()), id: \.offset) { _, process in
                HStack(spacing: 10) {
                    Text(process.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView(value: process.percent, total: max(100, leaders.first?.percent ?? 100))
                        .tint(TraceInk.delay).frame(width: 160)
                        .accessibilityLabel("Relative CPU usage")
                    Text("\(Int(process.percent.rounded()))%").frame(width: 52, alignment: .trailing).monospacedDigit()
                }.font(.callout)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .padding(14).background(.background, in: RoundedRectangle(cornerRadius: 13))
    }

    private var comparison: some View {
        Grid(alignment: .trailing, horizontalSpacing: 15, verticalSpacing: 10) {
            GridRow {
                Text("Display comparison").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                Text("Samples")
                Text("Typical noise").help("The middle noise reading. More negative is quieter.")
                Text("95% within").help("About 95 in 100 router replies arrived within this time. Lower is faster.")
                Text("Timeouts")
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            comparisonRow("External active", icon: "display", group: trace.external, active: displayed?.displays?.activeExternal == true)
            comparisonRow("Built-in only", icon: "laptopcomputer", group: trace.builtIn,
                          active: displayed?.displays?.activeExternal == false && displayed?.displays?.builtIn == true)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.primary.opacity(0.09), lineWidth: 0.8))
    }

    private func comparisonRow(_ name: String, icon: String, group: Summary, active: Bool) -> some View {
        GridRow {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(active ? Color.purple : .secondary).frame(width: 19)
                Text(name).fontWeight(active ? .medium : .regular)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(group.count.formatted())
            GradedValue(kind: .noise, value: group.medianNoise)
                .help("\(group.noiseCount) valid noise readings")
            GradedValue(kind: .router, value: group.p95)
                .help("95% of successful replies came back in this time or less. Timeouts are counted separately.")
            Text(group.attempts > 0 ? "\(group.timeoutCount) / \(group.attempts)" : "—")
        }.monospacedDigit()
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "internaldrive")
            Text(monitor.reviewName == nil ? "24h on this Mac" : "Read-only CSV")
                .help("History is pruned while sampling and when the app opens.")
            Text("·")
            Text(monitor.paused ? "Sampling paused" : monitor.reviewName == nil ? "Every 2 seconds" : "Live sampling continues")
            Spacer()
            Button("How to read") { showGuide.toggle() }.buttonStyle(.link)
                .popover(isPresented: $showGuide, arrowEdge: .top) {
                    ScrollView { guide }.frame(width: 374, height: 414)
                }
            Button("Open CSV…") { monitor.openRecording() }.controlSize(.small)
                .disabled(monitor.loadingRecording)
            Button("Export CSV…") { monitor.export() }.controlSize(.small)
                .disabled(!monitor.canExport)
        }.font(.caption).foregroundStyle(.secondary)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to read WiFiTrace").font(.headline)
            Text("Green means good, yellow means review and red means poor. Each reading gets its own rating. A strong signal can still stand out in high noise. Look at clarity and router replies together.")
            Text("Noise and signal use dBm. Lower noise is better. −95 dBm is quieter than −75 dBm. The dashed noise guide is yours to adjust.")
            Text("For signal, higher is better. −55 dBm is closer to zero and stronger than −75 dBm. Move closer if the signal is weak.")
            Text("Clarity is the gap between signal and noise, also called the signal-to-noise ratio. A signal of −60 dBm with noise of −90 dBm gives 30 dB. A bigger gap is better. Aim for 25 dB or more for calls.")
            Text("Wi-Fi link rate describes the local connection. Download and upload show current use. Neither measures your internet speed.")
            Text("Router delay measures a local round trip over Wi-Fi. A red triangle means no reply within 1.2 seconds. Select a timeout in the event list to jump to the first missed reply in a group. Some routers ignore probes.")
            Text("Click a graph for 15 seconds or drag across it to inspect a range. The selection lines up across all graphs. Release to compare readings and review events. Right-click for the visible range, zoom and flags.")
            Text("Purple bars mark external screens. Vertical lines show display or Wi-Fi changes. Blue dots show activity and orange dots show markers.")
            Text("All graphs shares a time axis across readings. Click a graph label to expand it. Top process CPU shows the busiest measured process at each point. That process can change.")
            Text("Clues → Apps shows processes near each incident. Timings compares repeated stalls with the times between them. Optional activity recording stays on this Mac and is excluded from CSV files.")
            Text("Clues → Compare before and after shows what changed around a marker or device change. Choose Connection summary for a plain-language report of this range.")
            Text("The table groups connected readings across this range. “95% within” describes the slower end of successful replies. Timeouts are separate. Compare similar networks, locations and workloads.")
            Text("Missing readings appear as gaps or dashes. This app stores no network names, addresses or display identifiers.")
        }.font(.callout).fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 354)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 18, height: 20)
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
    private func clearCursor() { hovered = nil; selected = nil }
    private func clearIfOutside() {
        hovered = nil
        if let selected, trace.nearest(to: selected) == nil { self.selected = nil }
    }
}
