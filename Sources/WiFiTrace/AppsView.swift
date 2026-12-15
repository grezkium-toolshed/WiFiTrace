import SwiftUI

struct FlagTimeButton: View {
    let flags: InvestigationFlags
    let moment: Date

    var body: some View {
        let saved = flags.moments.contains(moment)
        Button { flags.toggle(moment: moment) } label: {
            Image(systemName: saved ? "flag.fill" : "flag")
                .foregroundStyle(saved ? Color.orange : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(saved ? "Remove time flag" : "Flag this time in Timings")
        .accessibilityLabel(saved ? "Remove time flag" : "Flag time")
    }
}

struct AppsView: View {
    @Bindable var monitor: Monitor
    let report: Analysis
    let inspect: (Date) -> Void
    @State private var query = ""
    @State private var scope = 0
    @State private var editing: String?
    @State private var nickname = ""
    private var flags: InvestigationFlags { monitor.flags }

    private var visible: [AppLead] {
        let names = Set(report.apps.map(\.id))
        let missing = flags.apps.union(flags.names.keys).subtracting(names).sorted()
        let rows = report.apps + missing.map { AppLead(id: $0) }
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = rows.filter { item in
            let pinned = flags.apps.contains(item.id)
            guard item.matches(filter, alias: flags.names[item.id]) else { return false }
            if scope == 1 { return pinned }
            return scope == 2 || !filter.isEmpty || pinned || item.order > 0
        }
        return matches.filter { flags.apps.contains($0.id) } + matches.filter { !flags.apps.contains($0.id) }
    }

    var body: some View {
        if monitor.reviewName != nil {
            VStack(alignment: .leading, spacing: 10) {
                Label("App activity stays on the recording Mac", systemImage: "lock").font(.headline)
                Text("CSV files have no process or device history. Use Timings to review the recorded delays and changes.")
                Button("See timings") { monitor.investigation = .timings }
                Spacer()
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let leads = visible
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    TextField("Search app, parent or helper", text: $query).textFieldStyle(.roundedBorder)
                    Picker("Show apps", selection: $scope) {
                        Text("Near issues").tag(0)
                        Text("Flagged").tag(1)
                        Text("All").tag(2)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 223)
                }
                Text("Starts and busy processes in the 5 seconds before an issue. A flag keeps an app at the top. Names may be shortened by macOS.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if leads.isEmpty {
                            if !monitor.recordActivity && !report.hasActivity {
                                Text("Enable local activity under … to collect app evidence.")
                            } else if scope == 1 {
                                Text("No matching flags. Use the flag beside an app to keep it here.")
                            } else if query.isEmpty {
                                Text("No app overlaps yet. Choose All to browse recorded launches, or mark the next stutter.")
                            } else {
                                Text("No matching activity. Try a shorter process name.")
                            }
                        }
                        ForEach(leads) { item in card(item) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 5)
                }.id("\(scope)-\(query)")
            }.font(.callout)
            .onAppear {
                if let name = monitor.appFocus {
                    query = flags.names[name] ?? name
                    monitor.appFocus = nil
                }
            }
        }
    }

    private func card(_ item: AppLead) -> some View {
        let flagged = flags.apps.contains(item.id)
        let alias = flags.names[item.id]
        let newest = item.occurrences.first
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: item.order == 4 ? "checkmark.seal" : "app.dashed")
                    .foregroundStyle(TraceInk.delay)
                Text(alias ?? item.id).font(.headline).lineLimit(2).textSelection(.enabled)
                Button {
                    nickname = alias ?? ""
                    editing = item.id
                } label: { Image(systemName: "pencil") }
                .buttonStyle(.plain).help("Set a local display name")
                .accessibilityLabel("Name \(item.id)")
                Spacer()
                Button { flags.toggle(app: item.id) } label: {
                    Label(flagged ? "Flagged" : "Flag", systemImage: flagged ? "flag.fill" : "flag")
                        .foregroundStyle(flagged ? Color.orange : Color.secondary)
                }.controlSize(.small).help(flagged ? "Unflag app" : "Keep this app at the top")
            }
            if editing == item.id {
                HStack {
                    TextField("Local display name", text: $nickname)
                        .textFieldStyle(.roundedBorder).onSubmit { save(item.id) }
                    Button("Save") { save(item.id) }
                    if alias != nil {
                        Button("Reset") { nickname = ""; save(item.id) }
                    }
                    Button("Cancel") { editing = nil }
                }.controlSize(.small)
            }
            if alias != nil || !item.processes.isEmpty {
                Text(processLine(item)).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let timing = item.routine {
                Text(timing.description).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(item.beforeResults, id: \.name) { launch in
                VStack(alignment: .leading, spacing: 4) {
                    Label(launch.name, systemImage: "dot.radiowaves.left.and.right")
                        .font(.callout.weight(.semibold)).foregroundStyle(TraceInk.delay)
                    Text(launch.detail).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(TraceInk.delay.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if let newest {
                HStack {
                    Text(item.order == 4 ? "Logged scan request" :
                         item.comparisons.isEmpty ? "Observed nearby" : "Repeated timing match")
                        .font(.callout.weight(.medium)).foregroundStyle(TraceInk.delay)
                    Text("· \(item.occurrences.count) " + (item.occurrences.count == 1 ? "incident" : "incidents"))
                }
                occurrence(newest)
            } else if let last = item.latest {
                HStack {
                    Text("Last seen \(stamp(last))").monospacedDigit()
                    Spacer()
                    Button("Show on chart") { inspect(last) }.controlSize(.small)
                }
            } else if item.comparisons.isEmpty {
                Text("No recent starts in this history.").foregroundStyle(.secondary)
            }
            ForEach(Array(item.comparisons.enumerated()), id: \.offset) { _, comparison in
                Divider()
                Text(comparison.source.rawValue + " · " + comparison.label).fontWeight(.medium)
                Text(comparison.detail).monospacedDigit()
                if let order = comparison.orderDetail {
                    Label(order, systemImage: "clock.arrow.circlepath")
                        .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                }
                if let detail = comparison.scanDetail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if item.occurrences.count > 1 {
                DisclosureGroup("Earlier matches · \(item.occurrences.count - 1)") {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(item.occurrences.dropFirst()) { event in
                            Divider()
                            occurrence(event)
                        }
                    }
                }
            }
            if !item.occurrences.isEmpty || !item.comparisons.isEmpty || !item.beforeResults.isEmpty {
                Button("See timings") { monitor.investigation = .timings }.buttonStyle(.link)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(flagged ? Color.orange.opacity(0.65) : .primary.opacity(0.08)))
    }

    private func processLine(_ item: AppLead) -> String {
        if item.processes.isEmpty { return item.id }
        let important = Set(item.comparisons.map(\.label))
        let early = Set(item.beforeResults.map(\.name))
        let names = item.processes.sorted {
            if early.contains($0) != early.contains($1) { return early.contains($0) }
            let a = important.contains(item.id + " → " + $0)
            let b = important.contains(item.id + " → " + $1)
            return a == b ? $0 < $1 : a
        }
        return item.id + " → " + names.prefix(4).joined(separator: ", ") +
            (names.count > 4 ? " +\(names.count - 4)" : "")
    }

    private func save(_ process: String) {
        flags.rename(process, to: nickname)
        editing = nil
    }

    private func stamp(_ time: Date) -> String {
        time.formatted(.dateTime.day().month(.abbreviated).hour().minute().second())
    }

    private func occurrence(_ event: AppLead.Occurrence) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(event.id.kind.rawValue).fontWeight(.medium)
                Text(stamp(event.id.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                FlagTimeButton(flags: flags, moment: event.id.time)
                Button("Show on chart") { inspect(event.id.time) }.controlSize(.small)
            }
            Text(event.detail + (event.hasResults ? " · Wi-Fi results updated nearby" : ""))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
