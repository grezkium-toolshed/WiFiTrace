import SwiftUI

struct PatternView: View {
    @Bindable var monitor: Monitor
    let report: PatternReport?
    let updates: UpdateSchedule?
    let incidents: [Analysis.Incident]
    let apps: [AppLead]
    let live: Bool
    let inspect: (Date) -> Void
    @State private var includeNames = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if monitor.reviewName == nil && !monitor.flags.moments.isEmpty {
                    savedTimes
                }
                if let report {
                    timing(report.rhythm)
                    evidence(report)
                } else {
                    Label(live ? "Watching for repeated stalls" : "No repeating pattern found", systemImage: "waveform.path.ecg")
                        .font(.headline)
                    Text("Three similarly spaced router stalls suggest a schedule. WiFiTrace then checks whether later stalls occur more often at the predicted times than halfway between them.")
                }
                if let updates { resultSchedule(updates) }
                launchTimings
                recentTimes
                if monitor.reviewName == nil { options }
                if report != nil || updates != nil { sharing }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 6)
            .textSelection(.enabled)
        }
    }

    private func timing(_ rhythm: Recurrence) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(rhythm.supported ? "Repeats about every \(rhythm.interval)" : "Possible \(rhythm.interval) pattern",
                      systemImage: "repeat").font(.headline)
                Spacer()
                Button("Show last stall") { inspect(rhythm.end) }.controlSize(.small)
            }
            Text("\(rhythm.count) groups of \(rhythm.symptom) · \(stamp(rhythm.start)) – \(stamp(rhythm.end))")
                .monospacedDigit()
            if let next = rhythm.next, live {
                Label("Watch around \(stamp(next))", systemImage: "clock")
                    .fontWeight(.medium).foregroundStyle(TraceInk.delay)
            } else if live {
                Text("Historical pattern · Waiting for fresh evidence.").foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 20) {
                value("Predicted windows", rhythm.expected)
                value("Halfway between", rhythm.between)
            }
            Text("After three initial stalls, count \(rhythm.windowSeconds)-second windows with \(rhythm.symptom). Gaps are excluded.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(TraceInk.delay.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }

    private func stamp(_ t: Date) -> String {
        t.formatted(.dateTime.hour().minute().second())
    }

    private func resultSchedule(_ schedule: UpdateSchedule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Wi-Fi results about every \(schedule.rhythm.interval)", systemImage: "dot.radiowaves.left.and.right")
                .font(.headline)
            HStack {
                Text("\(schedule.rhythm.count) groups · Latest at \(stamp(schedule.rhythm.end))")
                Spacer()
                if let next = schedule.rhythm.next, monitor.running && monitor.recordActivity {
                    Text("Next around \(stamp(next))").foregroundStyle(TraceInk.radio)
                }
            }.monospacedDigit()
            if schedule.external.groups > 0 || schedule.builtIn.groups > 0 {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Display during updates").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Groups")
                        Text("With stalls")
                        Text("With timeouts")
                    }.font(.caption).foregroundStyle(.secondary)
                    Divider()
                    setupRow("External active", schedule.external)
                    setupRow("Built-in only", schedule.builtIn)
                }
                Text("Same schedule, different conditions. Location, access point and workload can differ. \(schedule.skipped) groups excluded because readings were incomplete or the setup changed.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let lead = schedule.launches.first {
                Button {
                    monitor.appFocus = lead.owner
                    monitor.investigation = .apps
                } label: {
                    let name = monitor.flags.names[lead.owner] ?? lead.owner
                    Label(name + (lead.owner == lead.name ? "" : " → " + lead.name), systemImage: "arrow.right.circle")
                }.buttonStyle(.link)
                Text(lead.detail).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Review update times") {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(schedule.rhythm.matches.reversed(), id: \.self) { time in
                        timeRow(time, name: "Wi-Fi results")
                    }
                }
            }
        }
        .padding(12)
        .background(TraceInk.radio.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setupRow(_ name: String, _ setup: UpdateSchedule.Setup) -> some View {
        GridRow {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(setup.groups)")
            Text(setup.groups > 0 ? "\(setup.stalled)" : "—")
            Text(setup.groups > 0 ? "\(setup.timedOut)" : "—")
        }.monospacedDigit()
    }

    @ViewBuilder private var launchTimings: some View {
        let relevant = apps.filter { $0.routine != nil && (!$0.occurrences.isEmpty || monitor.flags.apps.contains($0.id)) }
        let sorted = relevant.filter { monitor.flags.apps.contains($0.id) } +
            relevant.filter { !monitor.flags.apps.contains($0.id) }
        if monitor.reviewName == nil && !sorted.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Recurring app activity", systemImage: "calendar.badge.clock").font(.headline)
                Text("These launch schedules are measured separately from router stalls. Starts within 12 seconds count as one group per parent.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(sorted.prefix(3)) { app in schedule(app) }
                if sorted.count > 3 {
                    DisclosureGroup("More schedules · \(sorted.count - 3)") {
                        ForEach(sorted.dropFirst(3)) { app in schedule(app) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func schedule(_ app: AppLead) -> some View {
        if let timing = app.routine {
            let flagged = monitor.flags.apps.contains(app.id)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Button(monitor.flags.names[app.id] ?? app.id) {
                        monitor.appFocus = app.id
                        monitor.investigation = .apps
                    }.buttonStyle(.link)
                    Spacer()
                    Button { monitor.flags.toggle(app: app.id) } label: {
                        Label(flagged ? "Flagged" : "Flag app", systemImage: flagged ? "flag.fill" : "flag")
                            .foregroundStyle(flagged ? Color.orange : Color.secondary)
                    }.controlSize(.small)
                }
                Text(timing.description).monospacedDigit()
                Text("\(timing.rhythm.count) groups · Latest at \(stamp(timing.rhythm.end))")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(.background, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private var savedTimes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Flagged times", systemImage: "flag.fill").font(.headline).foregroundStyle(.orange)
            ForEach(monitor.flags.moments.sorted(by: >), id: \.self) { date in
                let kind = incidents.first { $0.time == date }?.kind.rawValue ??
                    (updates?.rhythm.matches.contains(date) == true ? "Wi-Fi results" : "Flagged reading")
                timeRow(date, name: kind)
            }
        }
    }

    @ViewBuilder private var recentTimes: some View {
        if !incidents.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Times to investigate", systemImage: "clock").font(.headline)
                ForEach(incidents.prefix(4)) { item in
                    timeRow(item.time, name: item.kind.rawValue)
                }
                if incidents.count > 4 {
                    Button("See all \(incidents.count) incidents") { monitor.investigation = .incidents }.buttonStyle(.link)
                }
            }
        }
    }

    private func timeRow(_ time: Date, name: String) -> some View {
        HStack {
            Text(name).fontWeight(.medium)
            Text(time.formatted(.dateTime.day().month(.abbreviated).hour().minute().second()))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer()
            if monitor.reviewName == nil { FlagTimeButton(flags: monitor.flags, moment: time) }
            Button("Show on chart") { inspect(time) }.controlSize(.small)
        }
    }

    private func value(_ title: String, _ score: Recurrence.Score) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(score.measured == 0 ? "—" : "\(score.hits) of \(score.measured)")
                    .font(.title3.weight(.semibold).monospacedDigit())
                if score.gaps > 0 { Text("\(score.gaps) skipped").font(.caption).foregroundStyle(.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func evidence(_ report: PatternReport) -> some View {
        if !report.requesters.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Logged Wi-Fi scan requests", systemImage: "checkmark.seal").font(.headline)
                Text("\(report.requesters.count) distinct requester labels near these stalls. Open Apps for names and matching times.")
                Text("The log identifies the caller. A parent is shown when its worker matched by name, ID and time. A retest is needed to show that the scan caused a stall.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if report.resultUpdates.measured > 0 || report.handoffs.measured > 0 {
            VStack(alignment: .leading, spacing: 5) {
                Label("Wi-Fi activity", systemImage: "dot.radiowaves.left.and.right").font(.headline)
                comparison("New scan results", report.resultUpdates)
                comparison("Access-point change", report.handoffs)
                Text("One scan can produce several updates. Updates alone do not identify a requester.")
                    .foregroundStyle(.secondary).font(.caption)
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            let devices = report.candidates.filter { $0.source == .device }
            if !devices.isEmpty {
                Label("Device changes", systemImage: "cable.connector").font(.headline)
                forEachClue(devices)
            }
            if !report.hasRecordingContext {
                Text("No private activity data. Shared CSVs contain timing and radio readings only.")
            } else {
                Button("Investigate apps and processes") { monitor.investigation = .apps }.buttonStyle(.link)
                Text("Process data covers \(report.processPairs) pairs of stalls and comparison windows.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func forEachClue(_ clues: [PatternReport.Clue]) -> some View {
        ForEach(Array(clues.enumerated()), id: \.offset) { _, clue in
            VStack(alignment: .leading, spacing: 3) {
                if clue.source != .request {
                    Text(clue.source.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Text(clue.label).font(.callout.weight(.semibold))
                Text(clue.detail).font(.caption.monospacedDigit())
                if let detail = clue.scanDetail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(.background, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    @ViewBuilder private func comparison(_ title: String, _ score: PatternReport.Comparison) -> some View {
        if score.measured > 0 {
            Text("\(title) · \(score.hits) of \(score.measured) stalls · \(score.controls) of \(score.measured) comparisons")
                .monospacedDigit()
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            if !monitor.probeEnabled {
                Text("Enable router checks under … to detect stalls.")
            } else if !monitor.recordActivity {
                Text("Local activity is off. Enable it under … for new process and scan evidence.")
            } else {
                if let data = monitor.latest?.activity?.evidence {
                    Text("Process starts " + (data.starts == nil ? "unavailable" : "on") +
                         " · Scan updates " + (data.updates == nil ? "unavailable" : "on"))
                        .foregroundStyle(.secondary).font(.caption)
                }
                Toggle("Check Wi-Fi request log after stalls (this session)", isOn: $monitor.checkLogs)
                Text(monitor.audit.enabled ? monitor.audit.status + " · Switch off and on to retry." :
                        "Optional · Reads recent system-wide scan requests with current permissions. No elevation or active Wi-Fi scan.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sharing: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            HStack {
                Button(copied ? "Copied" : "Copy summary") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    let text = [report?.summary(includeNames: includeNames), updates?.summary(includeNames: includeNames)]
                        .compactMap { $0 }.joined(separator: "\n\n")
                    copied = pasteboard.setString(text, forType: .string)
                }
                Toggle("Include process and device names", isOn: $includeNames)
                    .disabled(report?.requesters.isEmpty != false && report?.candidates.isEmpty != false && updates?.launches.isEmpty != false)
                    .onChange(of: includeNames) { copied = false }
            }
            Text("Copies timing, evidence counts and a suggested retest. Check the contents before sharing.")
                .font(.caption).foregroundStyle(.secondary)
        }.onChange(of: report?.rhythm.end) { copied = false }
            .onChange(of: updates?.rhythm.end) { copied = false }
    }
}
