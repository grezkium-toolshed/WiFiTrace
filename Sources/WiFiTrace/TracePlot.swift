import SwiftUI

enum TraceInk {
    static let good = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 0.21, green: 0.85, blue: 0.44, alpha: 1) :
            NSColor(srgbRed: 0.045, green: 0.54, blue: 0.22, alpha: 1)
    })
    static let review = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 1, green: 0.84, blue: 0.20, alpha: 1) :
            NSColor(srgbRed: 0.70, green: 0.55, blue: 0.0, alpha: 1)
    })
    static let poor = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 1, green: 0.38, blue: 0.37, alpha: 1) :
            NSColor(srgbRed: 0.85, green: 0.18, blue: 0.18, alpha: 1)
    })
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
    struct Actions {
        let zoom: (Date) -> Void
        let flags: InvestigationFlags?
    }

    let timeline: Timeline
    let kind: TraceKind
    let level: Int
    let cursor: Date?
    let hover: (Date?) -> Void
    let select: (Date) -> Void
    var compact = false
    var missing: String?
    var actions: Actions?
    var ranges: RangeActions?
    var comparison: RangeComparison.Split?
    @State private var pointedTime: Date?
    private var gutter: CGFloat { compact ? 3 : 38 }
    private var trailing: CGFloat { compact ? 4 : 9 }

    private func splitBands(_ split: RangeComparison.Split, width: CGFloat) -> some View {
        Canvas { context, size in
            let h = max(1, size.height - 14)
            for (start, end, color) in [(timeline.start, split.beforeEnd, TraceInk.delay),
                                        (split.afterStart, timeline.end, Color.purple)] {
                let x = gutter + width * start.timeIntervalSince(timeline.start) / timeline.duration
                let w = width * end.timeIntervalSince(start) / timeline.duration
                context.fill(Path(CGRect(x: x, y: 7, width: w, height: h)), with: .color(color.opacity(0.08)))
                context.fill(Path(CGRect(x: x, y: h + 10, width: w, height: 3)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var hasData: Bool {
        timeline.rows.contains { kind.value($0) != nil || (kind == .router && $0.usableProbe && $0.probe == .timeout) }
    }

    private struct Series: View, Equatable {
        let plot: TracePlot

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
            let a = lhs.plot, b = rhs.plot
            return a.timeline.revision == b.timeline.revision && a.kind == b.kind &&
                a.level == b.level && a.compact == b.compact && a.missing == b.missing &&
                (a.comparison == nil) == (b.comparison == nil) &&
                (a.cursor == nil) == (b.cursor == nil)
        }

        var body: some View {
            ZStack {
                Canvas { context, size in
                    plot.render(&context, size: size)
                }
                if !plot.hasData {
                    Text(plot.compact ? (plot.missing ?? "No readings") : plot.emptyLabel)
                        .font(plot.compact ? .caption : .callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.leading, plot.gutter)
                }
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - gutter - trailing)
            let lookup = { (point: CGPoint) in
                let part = max(0, min(1, (point.x - gutter) / width))
                let date = timeline.start.addingTimeInterval(timeline.duration * part)
                let height = max(1, geo.size.height - 14)
                let fraction = max(0, min(1, 1 - (point.y - 7) / height))
                return timeline.inspectTime(near: date, secondsPerPoint: timeline.duration / width,
                                            heightFraction: fraction, kind: kind)
            }
            ZStack {
                if let comparison {
                    splitBands(comparison, width: width)
                }
                Series(plot: self).equatable()
                if let cursor, cursor >= timeline.start && cursor <= timeline.end {
                    Canvas { context, size in
                        let x = gutter + cursor.timeIntervalSince(timeline.start) / timeline.duration * width
                        let h = max(1, size.height - 14)
                        context.fill(Path(CGRect(x: x - 0.5, y: 6, width: 1, height: h + 2)),
                                     with: .color(.primary.opacity(0.6)))
                        if let row = timeline.nearest(to: cursor), let value = kind.value(row) {
                            let (low, high) = timeline.scale(kind)
                            let y = 7 + h * (1 - max(0, min(1, (value - low) / (high - low))))
                            let dot = Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
                            context.fill(dot, with: .color(kind.grade(value)?.tone.ink ?? kind.color))
                            context.stroke(dot, with: .color(.init(nsColor: .windowBackgroundColor)), lineWidth: 1.5)
                        }
                    }
                }
            }
            .modifier(GraphInteraction(timeline: timeline, kind: kind, leading: gutter, width: width,
                                       ranges: ranges) { select(lookup($0)) })
            .onContinuousHover { phase in
                guard ranges?.brush == nil else { return }
                switch phase {
                case let .active(point):
                    let date = lookup(point)
                    if actions != nil { pointedTime = date }
                    hover(date)
                case .ended: hover(nil)
                }
            }
            .contextMenu {
                if let actions, let date = pointedTime ?? cursor ?? timeline.rows.last?.time,
                   date >= timeline.start && date <= timeline.end {
                    Text(date.formatted(.dateTime.day().month(.abbreviated).hour().minute().second()))
                    Button("Inspect 15 seconds") { select(date) }
                    if let ranges, let whole = GraphSelection(kind: kind, timeline: timeline, from: 0, to: 1) {
                        Button("Inspect visible range") { ranges.inspect(whole) }
                    }
                    if let sample = timeline.nearest(to: date) {
                        Button("Show in a 5-minute window") { actions.zoom(sample.time) }
                        if let flags = actions.flags {
                            Button(flags.moments.contains(sample.time) ? "Remove time flag" : "Flag in Timings") {
                                flags.toggle(moment: sample.time)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title + " history")
        .accessibilityValue(accessibilitySummary)
        .accessibilityHint(kind.explanation)
        .accessibilityAction(named: Text("Inspect reading")) {
            if let date = cursor ?? timeline.rows.last?.time { select(date) }
        }
        .accessibilityActions {
            if let ranges, let whole = GraphSelection(kind: kind, timeline: timeline, from: 0, to: 1) {
                Button("Inspect visible range") { ranges.inspect(whole) }
            }
        }
    }

    private var emptyLabel: String {
        if timeline.rows.isEmpty { return "No samples in this interval" }
        if let missing { return missing }
        if kind == .router && timeline.rows.last?.probe == .disabled { return "Router checks are off" }
        if (kind.radioLevel || kind == .router || kind == .transmit),
           !timeline.rows.contains(where: { $0.radio.state == .connected }) {
            return timeline.rows.last?.radio.connectionLabel ?? kind.unavailable
        }
        return kind.unavailable
    }

    private var accessibilitySummary: String {
        let current = cursor.map { timeline.nearest(to: $0) } ?? timeline.rows.last
        guard let latest = current else { return "No readings" }
        let value = kind.reading(latest)
        let label = kind.grade(for: latest).map { ", " + $0.tone.description + ($0.label == value.number ? "" : ", " + $0.label) } ?? ""
        return value.number + " " + value.unit + label
    }

    private func render(_ graphics: inout GraphicsContext, size: CGSize) {
        let w = max(1, size.width - gutter - trailing), h = max(1, size.height - 14)
        let top: CGFloat = 7, floor = top + h
        let box = CGRect(x: gutter, y: top, width: w, height: h)
        let ink = kind.color
        let primary = Color.primary
        let (low, high) = timeline.scale(kind)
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
        if kind == .noise || kind == .clarity {
            let value = y(kind == .clarity ? 25 : Double(level))
            segment(CGPoint(x: gutter, y: value), CGPoint(x: box.maxX, y: value), TraceInk.warning.opacity(0.76), 1, dash: [4, 4])
        }

        // Draw the full min/max range per horizontal pixel. A brief spike must survive zooming out.
        var stroke = Path(), fill = Path(), loneDots = Path(), lost = Path(), strip = Path()
        var bucket: (col: Int, x: CGFloat, first: CGFloat, min: CGFloat, max: CGFloat, last: CGFloat, worst: Double)?
        var stops = [(tone: RadioReading.Tone, location: CGFloat)]()
        var previousTone: RadioReading.Tone?
        var lastX: CGFloat = 0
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
            // Step between observed grades. Never invent yellow readings
            // during a sudden red-to-green jump. Gaps still break the path.
            if let tone = kind.grade(b.worst)?.tone {
                if let previousTone, previousTone != tone {
                    let halfway = ((lastX + b.x) / 2 - gutter) / w
                    stops.append((previousTone, halfway))
                    stops.append((tone, halfway))
                }
                lastX = b.x
                previousTone = tone
            }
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
            if let previous, row.time.timeIntervalSince(previous) >= 5.5 { finish(); closeStrip() }
            previous = row.time
            if row.displays?.activeExternal == true {
                if stripStart == nil { stripStart = xpos }
                stripEnd = xpos
            } else { closeStrip() }
            let value = kind.value(row)
            guard let value else {
                finish()
                if kind == .router && row.usableProbe && row.probe == .timeout {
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
                // At a day-wide zoom a single column may contain many readings.
                current.worst = kind == .noise || kind == .router ? max(current.worst, value) : min(current.worst, value)
                current.last = ypos; bucket = current
            } else {
                flush()
                bucket = (col, xpos, ypos, ypos, ypos, ypos, value)
            }
        }
        finish(); closeStrip()
        if let firstStop = stops.first, let previousTone {
            stops.insert((firstStop.tone, 0), at: 0)
            stops.append((previousTone, 1))
        }
        func shading(_ color: (RadioReading.Tone) -> Color) -> GraphicsContext.Shading {
            guard !stops.isEmpty else { return .color(previousTone.map(color) ?? ink) }
            let gradient = Gradient(stops: stops.map { .init(color: color($0.tone), location: $0.location) })
            return .linearGradient(gradient, startPoint: CGPoint(x: gutter, y: 0),
                                   endPoint: CGPoint(x: box.maxX, y: 0))
        }
        let line = shading(\.ink)
        if previousTone != nil {
            // Every graded trace shares its color transitions and gaps with
            // the fill. Mask only this layer so the line and markers stay crisp.
            graphics.drawLayer { area in
                // System colors keep the translucent areas vivid. The thin
                // stroke retains its higher-contrast colors on light surfaces.
                let colors = shading { tone in
                    switch tone {
                    case .good: .green
                    case .caution: .yellow
                    case .problem: .red
                    case .unknown: .clear
                    }
                }
                area.fill(fill, with: colors)
                area.blendMode = .destinationIn
                let fade = Gradient(stops: [
                    .init(color: .black.opacity(0.48), location: 0),
                    .init(color: .black.opacity(0.38), location: 0.55),
                    .init(color: .black.opacity(0.32), location: 0.82),
                    .init(color: .black.opacity(0.02), location: 1)
                ])
                area.fill(Path(box), with: .linearGradient(fade, startPoint: CGPoint(x: 0, y: top),
                                                          endPoint: CGPoint(x: 0, y: floor)))
            }
        } else {
            graphics.fill(fill, with: .linearGradient(Gradient(colors: [ink.opacity(0.21), ink.opacity(0.02)]),
                                                    startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: floor)))
        }
        graphics.stroke(stroke, with: line, style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
        graphics.fill(loneDots, with: line)
        graphics.fill(lost, with: .color(TraceInk.poor))
        // The split view reserves the bottom strip for the two periods.
        if kind == .noise && !compact && comparison == nil { graphics.fill(strip, with: .color(.purple.opacity(0.7))) }
        for event in timeline.events where !event.isTimeout && !compact {
            let xpos = x(event.time)
            if event.isActivity {
                if kind.radioLevel || kind == .download {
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
            let latestColor = kind.grade(for: timeline.rows.last)?.tone.ink ?? ink
            graphics.fill(Path(ellipseIn: CGRect(x: latestDot.x - 3, y: latestDot.y - 3, width: 6, height: 6)), with: .color(latestColor))
        }
    }
}

struct TimeScale: View {
    let timeline: Timeline
    var body: some View {
        GeometryReader { geo in
            let w = max(0, geo.size.width - 47)
            let divisions = w < 320 || timeline.duration < 10 ? 2 : 4
            ForEach(0...divisions, id: \.self) { i in
                let t = timeline.start.addingTimeInterval(Double(i) * timeline.duration / Double(divisions))
                Text(t.formatted(timeline.duration < 10 ? .dateTime.hour().minute().second().secondFraction(.fractional(1)) :
                                 timeline.duration <= 360 ? .dateTime.hour().minute().second() : .dateTime.hour().minute()))
                    .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
                    .position(x: 38 + w * CGFloat(i) / CGFloat(divisions) + (i == 0 ? 13 : i == divisions ? -19 : 0), y: 7)
            }
        }.frame(height: 15)
    }
}
