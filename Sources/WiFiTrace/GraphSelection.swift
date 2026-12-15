import Foundation

/// A drag follows the time axis, independent of the height of the readings.
/// Its endpoints never snap to a sample outside the painted area.
struct GraphSelection: Sendable, Equatable {
    let kind: TraceKind
    let window: ClosedRange<Date>

    init?(kind: TraceKind, timeline: Timeline, from: Double, to: Double) {
        guard from.isFinite, to.isFinite else { return nil }
        func time(_ fraction: Double) -> Date {
            if fraction <= 0 { return timeline.start }
            if fraction >= 1 { return timeline.end }
            return timeline.start.addingTimeInterval(timeline.duration * fraction)
        }
        let start = time(min(from, to)), end = time(max(from, to))
        guard end > start else { return nil }
        self.kind = kind
        window = start...end
    }

    var duration: TimeInterval { window.upperBound.timeIntervalSince(window.lowerBound) }
    var center: Date { window.lowerBound.addingTimeInterval(duration / 2) }

    var durationLabel: String {
        if duration < 60 {
            return duration.formatted(.number.precision(.fractionLength(0...1))) + " s"
        }
        return Duration.seconds(duration.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
    }

    var timeLabel: String {
        let start = window.lowerBound, end = window.upperBound
        var style = Date.FormatStyle.dateTime.hour().minute().second()
        if duration <= 300 { style = style.secondFraction(.fractional(1)) }
        if !Calendar.current.isDate(start, inSameDayAs: end) { style = style.day().month(.abbreviated) }
        return start.formatted(style) + " – " + end.formatted(style)
    }
}

/// Captured once per drag. Moving the cursor must not rebuild a day's
/// timeline, sort all the values or move the selected time boundaries.
struct IntervalDetails: Sendable {
    struct Point: Sendable {
        let time: Date
        let value: Double
    }

    let selection: GraphSelection
    let evidence: MomentEvidence
    let trace: Timeline
    let minimum: Point?
    let maximum: Point?
    let median: Double?
    let validCount: Int
    let activityCount: Int
    let firstTimeout: Date?
    let changes: [ChangeComparison.Anchor]
    let wifiChanged: Bool

    init(selection: GraphSelection, rows: [Sample]) {
        self.selection = selection
        let evidence = MomentEvidence(rows: rows, window: selection.window)
        self.evidence = evidence
        trace = Timeline(evidence.samples, end: evidence.end, span: selection.duration,
                         fixedRange: true, inspection: evidence.events)
        activityCount = evidence.samples.lazy.filter { $0.activity != nil }.count
        firstTimeout = evidence.samples.first { $0.usableProbe && $0.probe == .timeout }?.time
        // Keep the original timestamps of delayed observations and group the
        // devices a dock can add or remove in a single sample.
        let events = evidence.events.filter { $0.isPeripheral || $0.kind == .marker }
        changes = Dictionary(grouping: events, by: \.time).map { time, group in
            let names = group.filter { $0.kind == .marker || $0.kind == .screen } +
                group.filter { $0.kind != .marker && $0.kind != .screen }
            return ChangeComparison.Anchor(id: time, changes: names.map(\.title))
        }.sorted { $0.id < $1.id }
        wifiChanged = evidence.events.contains { $0.kind == .handoff || $0.kind == .channel } ||
            ChangeComparison.linkVaried(in: evidence.samples)
        let points = evidence.samples.compactMap { sample -> Point? in
            guard let value = selection.kind.value(sample), value.isFinite else { return nil }
            return Point(time: sample.time, value: value)
        }
        minimum = points.min { $0.value < $1.value }
        maximum = points.max { $0.value < $1.value }
        validCount = points.count
        let sorted = points.map(\.value).sorted()
        let n = sorted.count
        median = n == 0 ? nil : (sorted[(n - 1) / 2] + sorted[n / 2]) / 2
    }

    var focus: Date {
        let time: Date?
        switch selection.kind {
        case .signal, .clarity: time = minimum?.time
        case .router: time = maximum?.time ?? firstTimeout
        default: time = maximum?.time
        }
        return time ?? trace.nearest(to: selection.center)?.time ?? evidence.samples.first?.time ?? selection.center
    }

    func suggestedSplit(at point: Date?) -> Date {
        if let point, selection.window.contains(point) { return point }
        for kind in [ActivityEvent.Kind.marker, .screen] {
            if let event = evidence.events.filter({ $0.kind == kind }).min(by: {
                abs($0.time.timeIntervalSince(selection.center)) < abs($1.time.timeIntervalSince(selection.center))
            }) { return event.time }
        }
        return changes.min {
            abs($0.id.timeIntervalSince(selection.center)) < abs($1.id.timeIntervalSince(selection.center))
        }?.id ?? selection.center
    }
}
