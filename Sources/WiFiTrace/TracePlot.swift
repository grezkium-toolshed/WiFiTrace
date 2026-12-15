import SwiftUI

enum TraceInk {
    static let radio = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 0.20, green: 0.86, blue: 0.75, alpha: 1) :
            NSColor(srgbRed: 0.015, green: 0.49, blue: 0.42, alpha: 1)
    })
    static let delay = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 0.38, green: 0.70, blue: 1.0, alpha: 1) :
            NSColor(srgbRed: 0.13, green: 0.38, blue: 0.82, alpha: 1)
    })
    static let warning = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 1, green: 0.72, blue: 0.34, alpha: 1) :
            NSColor(srgbRed: 0.72, green: 0.34, blue: 0.0, alpha: 1)
    })
}

struct TracePlot: View {
    let timeline: Timeline
    let kind: TraceKind
    let level: Int
    let cursor: Date?
    let hover: (Date?) -> Void
    let select: (Date) -> Void
    var compact = false
    private var gutter: CGFloat { compact ? 3 : 38 }
    private var trailing: CGFloat { compact ? 4 : 9 }

    private var hasData: Bool {
        timeline.rows.contains { kind.value($0) != nil || (kind == .router && $0.probe == .timeout) }
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - gutter - trailing)
            let lookup = { (x: CGFloat) in
                timeline.start.addingTimeInterval(timeline.duration * max(0, min(1, (x - gutter) / width)))
            }
            ZStack {
                Canvas { context, size in
                    render(&context, size: size)
                }
                if !hasData {
                    Text(compact ? "No readings" : emptyLabel)
                        .font(compact ? .caption : .callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.leading, gutter)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case let .active(point): hover(lookup(point.x))
                case .ended: hover(nil)
                }
            }
            .onTapGesture { point in select(lookup(point.x)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title + " history")
        .accessibilityValue(accessibilitySummary)
    }

    private var emptyLabel: String {
        if timeline.rows.isEmpty { return "No samples in this interval" }
        if kind == .router && timeline.rows.last?.probe == .disabled { return "Router checks are off" }
        return kind.unavailable
    }

    private var accessibilitySummary: String {
        let current = cursor.map { timeline.nearest(to: $0) } ?? timeline.rows.last
        guard let latest = current else { return "No readings" }
        let value = kind.reading(latest)
        return value.number + " " + value.unit
    }

    private func render(_ graphics: inout GraphicsContext, size: CGSize) {
        let w = max(1, size.width - gutter - trailing), h = max(1, size.height - 14)
        let top: CGFloat = 7, floor = top + h
        let box = CGRect(x: gutter, y: top, width: w, height: h)
        let ink = kind.color
        let primary = Color.primary
        let (low, high) = kind.range(timeline.rows)
        let ticks = [low, (low + high) / 2, high]
        func x(_ date: Date) -> CGFloat {
            gutter + date.timeIntervalSince(timeline.start) / timeline.duration * w
        }
        func y(_ value: Double) -> CGFloat {
            floor - h * CGFloat(max(0, min(1, (value - low) / (high - low))))
        }
        func segment(_ from: CGPoint, _ to: CGPoint, _ color: Color, _ thickness: CGFloat = 0.75, dash: [CGFloat] = []) {
            var line = Path()
            line.move(to: from); line.addLine(to: to)
            graphics.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: thickness, dash: dash))
        }
        for tick in ticks {
            let pos = y(tick)
            segment(CGPoint(x: gutter, y: pos), CGPoint(x: box.maxX, y: pos), primary.opacity(0.13))
            if compact { continue }
            let label = Text(kind.tick(tick)).font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            graphics.draw(label, at: CGPoint(x: gutter - 7, y: pos), anchor: .trailing)
        }
        for i in 1...3 {
            let xpos = gutter + w * CGFloat(i) / 4
            segment(CGPoint(x: xpos, y: top), CGPoint(x: xpos, y: floor), primary.opacity(0.08), 0.65)
        }
        if kind == .noise {
            let value = y(Double(level))
            segment(CGPoint(x: gutter, y: value), CGPoint(x: box.maxX, y: value), TraceInk.warning.opacity(0.76), 1, dash: [4, 4])
        }

        // Draw the full min/max range per horizontal pixel. A brief spike must survive zooming out.
        var stroke = Path(), fill = Path(), loneDots = Path(), lost = Path(), strip = Path()
        var bucket: (col: Int, x: CGFloat, first: CGFloat, min: CGFloat, max: CGFloat, last: CGFloat)?
        var previous: Date?
        var first: CGPoint?, last: CGPoint?
        var latestDot: CGPoint?
        func emit(_ p: CGPoint) {
            if first == nil {
                stroke.move(to: p); fill.move(to: CGPoint(x: p.x, y: floor)); first = p
            } else { stroke.addLine(to: p) }
            fill.addLine(to: p); last = p; latestDot = p
        }
        func flush() {
            guard let b = bucket else { return }
            emit(CGPoint(x: b.x, y: b.first))
            if b.min != b.max {
                emit(CGPoint(x: b.x, y: b.min)); emit(CGPoint(x: b.x, y: b.max))
                emit(CGPoint(x: b.x, y: b.last))
            }
            bucket = nil
        }
        func finish() {
            flush()
            if let first, let last {
                fill.addLine(to: CGPoint(x: last.x, y: floor)); fill.closeSubpath()
                if first.x == last.x { loneDots.addEllipse(in: CGRect(x: first.x - 1.6, y: first.y - 1.6, width: 3.2, height: 3.2)) }
            }
            first = nil; last = nil
        }

        var stripStart: CGFloat?, stripEnd: CGFloat = 0
        func closeStrip() {
            if let begin = stripStart { strip.addRect(CGRect(x: begin, y: floor + 3, width: max(1, stripEnd - begin), height: 3)) }
            stripStart = nil
        }
        for row in timeline.rows {
            let xpos = x(row.time)
            if let previous, row.time.timeIntervalSince(previous) > 5.5 { finish(); closeStrip() }
            previous = row.time
            if row.displays?.activeExternal == true {
                if stripStart == nil { stripStart = xpos }
                stripEnd = xpos
            } else { closeStrip() }
            let value = kind.value(row)
            guard let value else {
                finish()
                if kind == .router && row.probe == .timeout {
                    lost.move(to: CGPoint(x: xpos - 3.5, y: top))
                    lost.addLine(to: CGPoint(x: xpos + 3.5, y: top))
                    lost.addLine(to: CGPoint(x: xpos, y: top + 6)); lost.closeSubpath()
                }
                continue
            }
            let ypos = y(value)
            let col = Int(xpos)
            if var current = bucket, current.col == col {
                current.min = min(current.min, ypos); current.max = max(current.max, ypos)
                current.last = ypos; bucket = current
            } else {
                flush()
                bucket = (col, xpos, ypos, ypos, ypos, ypos)
            }
        }
        finish(); closeStrip()
        graphics.fill(fill, with: .linearGradient(Gradient(colors: [ink.opacity(0.21), ink.opacity(0.02)]),
                                                startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: floor)))
        graphics.stroke(stroke, with: .color(ink), style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
        graphics.fill(loneDots, with: .color(ink))
        graphics.fill(lost, with: .color(.red))
        if kind == .noise && !compact { graphics.fill(strip, with: .color(.purple.opacity(0.7))) }
        for event in timeline.events where !event.isTimeout && !compact {
            let xpos = x(event.time)
            if event.isActivity {
                if kind == .noise || kind == .signal || kind == .download {
                    graphics.fill(Path(ellipseIn: CGRect(x: xpos - 2.8, y: top - 2.8, width: 5.6, height: 5.6)),
                                  with: .color(TraceInk.delay))
                }
                continue
            }
            let highlight = event.symbol == "flag.fill"
            let color: Color = highlight ? .orange : .purple
            segment(CGPoint(x: xpos, y: top), CGPoint(x: xpos, y: floor), color.opacity(0.72), 1, dash: [3, 3])
            if highlight { graphics.fill(Path(ellipseIn: CGRect(x: xpos - 3.5, y: top - 3.5, width: 7, height: 7)), with: .color(color)) }
        }
        if let latestDot, let lastTime = timeline.rows.last?.time,
           abs(x(lastTime) - latestDot.x) <= 1, cursor == nil {
            graphics.fill(Path(ellipseIn: CGRect(x: latestDot.x - 3, y: latestDot.y - 3, width: 6, height: 6)), with: .color(ink))
        }
        if let cursor, cursor >= timeline.start && cursor <= timeline.end {
            let pos = x(cursor)
            segment(CGPoint(x: pos, y: top - 1), CGPoint(x: pos, y: floor), primary.opacity(0.6), 1)
            if let row = timeline.nearest(to: cursor),
               let v = kind.value(row) {
                let dot = Path(ellipseIn: CGRect(x: pos - 4, y: y(v) - 4, width: 8, height: 8))
                graphics.fill(dot, with: .color(ink)); graphics.stroke(dot, with: .color(.init(nsColor: .windowBackgroundColor)), lineWidth: 1.5)
            }
        }
    }
}

struct TimeScale: View {
    let timeline: Timeline
    var body: some View {
        GeometryReader { geo in
            let w = max(0, geo.size.width - 47)
            ForEach(0..<5, id: \.self) { i in
                let t = timeline.start.addingTimeInterval(Double(i) * timeline.duration / 4)
                Text(t.formatted(timeline.duration <= 360 ? .dateTime.hour().minute().second() : .dateTime.hour().minute()))
                    .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
                    .position(x: 38 + w * CGFloat(i) / 4 + (i == 0 ? 13 : i == 4 ? -25 : 0), y: 7)
            }
        }.frame(height: 15)
    }
}
