import SwiftUI

struct InspectionSheet: View {
    let monitor: Monitor
    let target: Monitor.Inspection
    let reveal: (Date) -> Void
    @State private var details: IntervalDetails?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content.frame(width: 788, height: target.selection == nil ? 546 : 610)
    }

    @ViewBuilder private var content: some View {
        if let selection = target.selection, details == nil {
            VStack(spacing: 14) {
                ProgressView("Reading the selected interval…")
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .task {
                let rows = monitor.inspectionRows(in: selection.window)
                let result = await Task.detached(priority: .userInitiated) {
                    IntervalDetails(selection: selection, rows: rows)
                }.value
                if !Task.isCancelled { details = result }
            }
        } else {
            InspectorHost(content: MomentInspector(monitor: monitor, time: target.id, interval: details,
                                                   reveal: reveal, dismiss: dismiss))
        }
    }
}

// Keep the sheet's size independent of the lazy rows and plots it presents.
// The outer sheet owns dismissal, including when the comparison is visible.
private struct InspectorHost: NSViewControllerRepresentable {
    let content: MomentInspector

    func makeNSViewController(context: Context) -> NSHostingController<MomentInspector> {
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = []
        return controller
    }

    func updateNSViewController(_ controller: NSHostingController<MomentInspector>, context: Context) {
        controller.rootView = content
    }
}

struct IntervalSummary: View {
    let details: IntervalDetails
    let selected: Date
    let pick: (Date) -> Void
    private var kind: TraceKind { details.selection.kind }

    private var names: (low: String, high: String) {
        switch kind {
        case .noise: ("Quietest", "Noisiest")
        case .signal: ("Weakest", "Strongest")
        case .router: ("Fastest", "Slowest")
        default: ("Lowest", "Highest")
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if let low = details.minimum, let high = details.maximum, let median = details.median {
                if low.value == high.value {
                    jump(details.validCount == 1 ? "Only reading" : "Unchanged · first reading", point: low)
                } else {
                    jump(names.low, point: low)
                    Divider().padding(.vertical, 6)
                    VStack(spacing: 3) {
                        Text("Typical (median)").font(.caption).foregroundStyle(.secondary)
                        value(median)
                    }
                    .frame(maxWidth: .infinity)
                    .help("The middle of the recorded values. Missing readings and timeouts are excluded.")
                    Divider().padding(.vertical, 6)
                    jump(names.high, point: high)
                }
            } else {
                Text(emptyMessage)
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
            }
            if kind == .router, let timeout = details.firstTimeout {
                Divider().padding(.vertical, 6)
                let count = details.trace.timeoutCount
                Button { pick(timeout) } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            if count > 1 { Text("First") }
                            Image(systemName: "scope")
                            Text(timeout.formatted(.dateTime.hour().minute().second()))
                        }.font(.caption).foregroundStyle(selected == timeout ? Color.accentColor : .secondary)
                        Label(count == 1 ? "1 timeout" : "\(count) timeouts", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.semibold)).foregroundStyle(TraceInk.poor)
                    }
                    .frame(minWidth: 112, maxHeight: .infinity)
                    .background(selected == timeout ? Color.accentColor.opacity(0.11) : .clear,
                                in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Jump to the first timeout")
            }
        }
        .lineLimit(1).minimumScaleFactor(0.84).monospacedDigit()
        .padding(5).frame(height: 54)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private var emptyMessage: String {
        guard kind == .router else { return "No readings for this graph in the selected range." }
        return details.firstTimeout == nil ? "No router checks recorded in this range." :
            "The router didn’t reply to any recorded checks."
    }

    private func jump(_ label: String, point: IntervalDetails.Point) -> some View {
        Button { pick(point.time) } label: {
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Text(label)
                    Image(systemName: "scope")
                    Text(point.time.formatted(.dateTime.hour().minute().second()))
                }.font(.caption).foregroundStyle(selected == point.time ? Color.accentColor : .secondary)
                value(point.value)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(selected == point.time ? Color.accentColor.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Jump to this reading")
    }

    private func value(_ number: Double) -> some View {
        IntervalValue(kind: kind, number: number)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
    }
}

struct IntervalValue: View {
    let kind: TraceKind
    let number: Double?

    @ViewBuilder var body: some View {
        if let number {
            switch kind {
            case .download, .upload: Text(Workload.rate(number))
            case .topCPU: Text(number.formatted(.number.precision(.fractionLength(0...1))) + "%")
            case .transmit: Text(number.formatted(.number.precision(.fractionLength(0...1))) + " Mbps")
            default: GradedValue(kind: kind, value: number)
            }
        } else {
            Text("—").foregroundStyle(.secondary).accessibilityLabel("No readings")
        }
    }
}
