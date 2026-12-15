import SwiftUI

struct RangeComparisonView: View {
    let details: IntervalDetails
    let level: Int
    let back: (Date) -> Void
    let dismiss: DismissAction
    @State private var split: RangeComparison.Split
    @State private var result: RangeComparison?

    init(details: IntervalDetails, level: Int, initial: Date, dismiss: DismissAction, back: @escaping (Date) -> Void) {
        self.details = details
        self.level = level
        self.dismiss = dismiss
        self.back = back
        _split = State(initialValue: RangeComparison.Split(details.selection, at: initial))
    }

    private var span: GraphSelection { details.selection }
    private var anchor: ChangeComparison.Anchor? { details.changes.first { $0.id == split.time } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { back(split.time) } label: { Label("Back to range", systemImage: "chevron.backward") }
                    .keyboardShortcut(.cancelAction)
                Text("Before and after").font(.title2.bold())
                Spacer()
                Text(span.timeLabel + "  ·  " + span.durationLabel)
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            controls
            VStack(spacing: 5) {
                HStack {
                    Label(span.kind.title, systemImage: span.kind.symbol).fontWeight(.semibold)
                    Spacer()
                    Text("Click the graph to move the split").font(.callout).foregroundStyle(.secondary)
                }
                TracePlot(timeline: details.trace, kind: span.kind, level: level,
                          cursor: split.time, hover: { _ in }, select: choose, comparison: split)
                    .frame(minHeight: 54, idealHeight: 95, maxHeight: 95)
                TimeScale(timeline: details.trace)
            }
            .padding(11).background(.background, in: RoundedRectangle(cornerRadius: 12))
            if let result, result.split == split {
                table(result)
                notes(result)
            } else {
                ProgressView("Comparing readings…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                ReadingKey()
                Spacer()
                Text("Timing alone can’t establish the cause.").font(.callout).foregroundStyle(.secondary)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(17)
        .task(id: split) {
            let details = details, point = split
            let comparison = await Task.detached(priority: .userInitiated) {
                RangeComparison(details, split: point)
            }.value
            if !Task.isCancelled, point == split { result = comparison }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Text("Split at").fontWeight(.medium)
            Menu {
                Button("Middle of range · " + stamp(span.center)) { choose(span.center) }
                if !details.changes.isEmpty {
                    Divider()
                    ForEach(details.changes) { event in
                        Button(stamp(event.id) + " · " + event.label) { choose(event.id) }
                    }
                }
            } label: {
                let name = anchor?.label ?? (split.time == span.center ? "Middle of range" : "Selected time")
                Text(stamp(split.time) + " · " + name).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(anchor?.changes.joined(separator: "\n") ?? "Choose a marker, device change or the middle of the range")
            step(-1)
            step(1)
            Toggle("Skip 10 s on each side", isOn: Binding(
                get: { split.gap > 0 },
                set: { split = .init(span, at: split.time, skip: $0) }
            ))
            .fixedSize().disabled(!split.canSkip)
            .help("Exclude 20 seconds while equipment settles. This needs more than 10 seconds on both sides.")
        }
    }

    private func choose(_ time: Date) {
        split = .init(span, at: time, skip: split.gap > 0)
    }

    private func step(_ direction: Int) -> some View {
        let rows = details.evidence.samples
        let i = rows.lowerBound(split.time, by: \.time)
        let atSample = i < rows.count && rows[i].time == split.time
        let next = direction < 0 ? i - 1 : (atSample ? i + 1 : i)
        let title = direction < 0 ? "Split at previous reading" : "Split at next reading"
        return Button {
            if rows.indices.contains(next) { choose(rows[next].time) }
        } label: { Image(systemName: direction < 0 ? "chevron.left" : "chevron.right") }
        .accessibilityLabel(title).help(title).disabled(!rows.indices.contains(next))
    }

    private func stamp(_ time: Date) -> String {
        time.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(1)))
    }

    private func table(_ comparison: RangeComparison) -> some View {
        let a = comparison.before.summary, b = comparison.after.summary
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            GridRow {
                Text("Typical (median)").help("The middle value of the available readings in each period.")
                column("Before", color: TraceInk.delay, count: a.count)
                column("After", color: .purple, count: b.count)
                Text("Change")
            }.font(.callout.weight(.semibold))
            Divider()
            ForEach(comparison.readings) { reading in
                GridRow {
                    Label(reading.kind.title, systemImage: reading.kind.symbol)
                        .fontWeight(reading.kind == span.kind ? .semibold : .regular)
                        .help(reading.kind.explanation)
                    cell(reading.kind, reading.before, count: reading.beforeCount, total: a.count)
                    cell(reading.kind, reading.after, count: reading.afterCount, total: b.count)
                    Text(reading.change)
                        .foregroundStyle(min(reading.beforeCount, reading.afterCount) < 2 ? .secondary : .primary)
                }
            }
            Divider()
            frequency("Replies ≥100 ms", symbol: "clock", color: TraceInk.warning,
                      before: comparison.before.slowReplies, outOf: a.replyCount,
                      after: comparison.after.slowReplies, outOf: b.replyCount)
            frequency("Router timeouts", symbol: "clock.badge.exclamationmark", color: TraceInk.poor,
                      before: a.timeoutCount, outOf: a.attempts, after: b.timeoutCount, outOf: b.attempts)
        }
        .monospacedDigit()
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func column(_ name: String, color: Color, count: Int) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 13, height: 4)
            Text(name)
            Text(count == 1 ? "1 sample" : "\(count) samples").font(.caption).foregroundStyle(.secondary)
        }.frame(minWidth: 157, alignment: .leading)
    }

    private func cell(_ kind: TraceKind, _ value: Double?, count: Int, total: Int) -> some View {
        HStack(spacing: 6) {
            IntervalValue(kind: kind, number: value).fontWeight(.medium)
            if count < total {
                Text("(\(count))").font(.caption).foregroundStyle(.secondary)
                    .help("\(count) numeric readings out of \(total) samples")
                    .accessibilityLabel("\(count) readings out of \(total)")
            }
        }
    }

    private func frequency(_ name: String, symbol: String, color: Color, before: Int, outOf a: Int,
                           after: Int, outOf b: Int) -> some View {
        func fraction(_ count: Int, _ total: Int) -> String {
            let rate = Double(count) / Double(total)
            if count > 0 && rate < 0.001 { return "<0.1%" }
            if count < total && rate > 0.999 { return ">99.9%" }
            return rate.formatted(.percent.precision(.fractionLength(0...1)))
        }
        func count(_ value: Int, _ total: Int) -> some View {
            Text(total == 0 ? "—" : "\(value) of \(total)")
                .foregroundStyle(total == 0 ? Color.secondary : value > 0 ? color : .primary)
        }
        return GridRow {
            Label(name, systemImage: symbol)
            count(before, a)
            count(after, b)
            if min(a, b) >= 2 {
                Text(fraction(before, a) + " → " + fraction(after, b))
            } else {
                Text(min(a, b) == 0 ? "No comparison" : "Too few checks").foregroundStyle(.secondary)
            }
        }
    }

    private func notes(_ comparison: RangeComparison) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if min(comparison.before.summary.count, comparison.after.summary.count) < 2 {
                Label("Move the split or select a wider range. Changes need two readings on each side.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(TraceInk.warning)
            } else if comparison.hasGaps {
                Label("There are gaps in this range. Only recorded readings contribute to the comparison.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(TraceInk.warning)
            }
            if details.wifiChanged {
                Label("Wi-Fi state, channel or access point varied in this range.", systemImage: "wifi")
                    .foregroundStyle(TraceInk.warning)
            }
            if let otherChanges {
                Label("Also recorded · " + otherChanges, systemImage: "list.bullet")
                    .help("See Events for the full list and times.")
            }
            Text("Counts in parentheses show available readings. Delay uses replies only. Timeouts use all checks sent.")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private var otherChanges: String? {
        var names = Array((anchor?.changes ?? []).dropFirst())
        var count = names.count
        for event in details.changes where event.id != split.time {
            count += event.changes.count
            if names.count < 2 { names.append(contentsOf: event.changes.prefix(2 - names.count)) }
        }
        guard count > 0 else { return nil }
        return names.prefix(2).joined(separator: " · ") + (count > 2 ? "  +\(count - 2)" : "")
    }
}
