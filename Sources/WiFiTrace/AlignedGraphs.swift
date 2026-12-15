import SwiftUI

/// A common horizontal scale keeps the selected instant aligned across rows.
/// The inspector reuses this view with a fixed, shorter timeline.
struct AlignedGraphs: View {
    let trace: Timeline
    let level: Int
    let cursor: Date?
    let hover: (Date?) -> Void
    let select: (Date) -> Void
    var expand: ((TraceKind) -> Void)?
    var includeTraffic = true
    var includeCPU = true
    var dense = false
    var trafficOff = false
    var actions: TracePlot.Actions?
    var ranges: RangeActions?

    private var kinds: [TraceKind] {
        var list: [TraceKind] = [.noise, .signal, .clarity, .router, .transmit]
        if includeTraffic { list += [.download, .upload] }
        if includeCPU { list.append(.topCPU) }
        return list
    }

    private var sample: Sample? {
        if let cursor { return trace.nearest(to: cursor) }
        return trace.rows.last
    }

    var body: some View {
        let showing = sample
        let labelWidth: CGFloat = dense ? 135 : 156
        VStack(spacing: 0) {
            ForEach(kinds, id: \.self) { kind in
                if kind != .noise { Divider() }
                HStack(spacing: dense ? 3 : 7) {
                    Group {
                        if let expand {
                            Button { expand(kind) } label: { reading(kind, showing) }
                                .buttonStyle(.plain)
                                .help("Open the \(kind.title.lowercased()) graph")
                        } else {
                            reading(kind, showing)
                        }
                    }.frame(width: labelWidth, alignment: .leading)
                    TracePlot(timeline: trace, kind: kind, level: level, cursor: cursor,
                              hover: hover, select: select,
                              missing: kind.traffic && trafficOff ? "Traffic measurement is off" : nil,
                              actions: actions, ranges: ranges)
                }
                .frame(maxHeight: .infinity)
                .padding(.vertical, dense ? 1 : 2)
            }
            TimeScale(timeline: trace)
                .padding(.leading, labelWidth + (dense ? 3 : 7)).padding(.top, 3)
        }
    }

    private func reading(_ kind: TraceKind, _ row: Sample?) -> some View {
        let value = kind.reading(row)
        return VStack(alignment: .leading, spacing: dense ? 1 : 3) {
            HStack(spacing: 4) {
                Image(systemName: kind.symbol).foregroundStyle(kind.color)
                    .frame(width: 14).accessibilityHidden(true)
                Text(kind.title)
            }.font(dense ? .caption.weight(.medium) : .callout.weight(.medium))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.number)
                    .font(.system(size: dense ? 14 : 16, weight: .semibold, design: .rounded))
                if !value.unit.isEmpty {
                    Text(value.unit).foregroundStyle(.secondary).font(.caption)
                }
                ReadingLabel(kind: kind, sample: row)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.80).monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .help(kind.explanation)
        .accessibilityElement(children: .combine)
    }
}
