import Foundation

enum Span: Int, CaseIterable, Identifiable {
    case minutes = 300, halfHour = 1800, twoHours = 7200, day = 86400
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .minutes: "5m"
        case .halfHour: "30m"
        case .twoHours: "2h"
        case .day: "24h"
        }
    }
}

struct Summary: Sendable {
    let count: Int
    let medianNoise: Double?
    let medianReply: Double?
    let p95: Double?
    let timeoutCount: Int
    let attempts: Int
    var replyCount: Int { attempts - timeoutCount }
    let noiseCount: Int

    init(_ samples: [Sample]) {
        count = samples.count
        let noise = samples.compactMap { $0.radio.validNoise.map(Double.init) }.sorted()
        let replies = samples.compactMap { $0.usableProbe ? $0.latency : nil }.sorted()
        noiseCount = noise.count
        medianNoise = Self.percentile(noise, fraction: 0.5)
        medianReply = Self.percentile(replies, fraction: 0.5)
        p95 = Self.percentile(replies, fraction: 0.95)
        timeoutCount = samples.reduce(0) { $0 + ($1.usableProbe && $1.probe == .timeout ? 1 : 0) }
        attempts = replies.count + timeoutCount
    }

    static func percentile(_ sorted: [Double], fraction: Double) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let position = Double(sorted.count - 1) * fraction
        let lower = Int(position)
        let upper = min(lower + 1, sorted.count - 1)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }
}

struct Timeline: Sendable {
    struct Event: Identifiable, Sendable {
        let time: Date
        let text: String
        let symbol: String
        var id: Date { time }
        var isTimeout: Bool { symbol == "clock.badge.exclamationmark" }
        var isActivity: Bool {
            !isTimeout && symbol != "display" && symbol != "wifi" && symbol != "flag.fill"
        }
    }
    // Chart bounds and paths belong to a single immutable set of samples.
    // Moving the cursor should never rescan a full day's data.
    let revision = UUID()
    private let bounds: [TraceKind: (low: Double, high: Double)]
    func scale(_ kind: TraceKind) -> (low: Double, high: Double) {
        bounds[kind] ?? kind.range(rows)
    }
    let rows: [Sample]
    let start: Date
    let end: Date
    let external: Summary
    let builtIn: Summary
    let events: [Event]
    let timeoutCount: Int
    var duration: TimeInterval { end.timeIntervalSince(start) }

    init(_ rows: [Sample] = [], end: Date = Date(), span: TimeInterval = 300, fixedRange: Bool = false,
         inspection: [MomentEvidence.Event]? = nil) {
        self.rows = rows
        bounds = Dictionary(uniqueKeysWithValues: TraceKind.allCases.map { ($0, $0.range(rows)) })
        self.end = end
        let oldest = rows.first?.time ?? end
        start = fixedRange ? end.addingTimeInterval(-span) :
            max(end.addingTimeInterval(-span), min(oldest, end.addingTimeInterval(-60)))
        var withDisplay = [Sample](), withoutDisplay = [Sample]()
        var previous: Sample?
        var changes = [Event]()
        var timeouts = 0
        var timeoutEnd = 0
        for (index, sample) in rows.enumerated() {
            if sample.radio.state == .connected, let screens = sample.displays {
                if screens.activeExternal { withDisplay.append(sample) }
                else if screens.builtIn { withoutDisplay.append(sample) }
            }
            // Delayed log queries belong at their original timestamps in Clues,
            // never at the later time their results were saved.
            let observations = sample.changes(after: previous).filter { $0.kind != .scanRequest }
            var parts = observations.map(\.description)
            var symbol = observations.first?.symbol ?? "display"
            if observations.contains(where: { $0.kind == .screen }) { symbol = "display" }
            // Make a burst selectable even on a day-long trace. Each missing
            // reply still has its own triangle and is counted separately.
            if sample.usableProbe && sample.probe == .timeout && index >= timeoutEnd {
                timeoutEnd = index + 1
                while timeoutEnd < rows.count,
                      rows[timeoutEnd].probe == .timeout,
                      rows[timeoutEnd].continuesProbes(after: rows[timeoutEnd - 1]) {
                    timeoutEnd += 1
                }
                let count = timeoutEnd - index
                timeouts += count
                if parts.isEmpty { symbol = "clock.badge.exclamationmark" }
                parts.append(count == 1 ? "Router timeout" : "\(count) router timeouts")
            }
            if sample.marked { symbol = "flag.fill" }
            if !parts.isEmpty {
                changes.append(Event(time: sample.time, text: parts.joined(separator: " · "), symbol: symbol))
            }
            previous = sample
        }
        external = Summary(withDisplay)
        builtIn = Summary(withoutDisplay)
        timeoutCount = timeouts
        if let inspection {
            // In the detailed window, use exact event times even for process
            // starts or log events collected on a later sampling tick.
            events = inspection.reversed().compactMap { event in
                guard event.symbol != "clock", event.symbol != "waveform" else { return nil }
                return Event(time: event.time, text: event.title, symbol: event.symbol)
            }
        } else {
            events = changes.reversed()
        }
    }

    func nearest(to date: Date) -> Sample? {
        guard !rows.isEmpty else { return nil }
        var a = 0, b = rows.count
        while a < b {
            let mid = (a + b) / 2
            if rows[mid].time < date { a = mid + 1 } else { b = mid }
        }
        let left = rows[max(0, a - 1)], right = rows[min(rows.count - 1, a)]
        let result = abs(left.time.timeIntervalSince(date)) <= abs(right.time.timeIntervalSince(date)) ? left : right
        return abs(result.time.timeIntervalSince(date)) < 3.5 ? result : nil
    }

    /// A single graph column on a day-long trace can contain a minute or
    /// more of samples. Match the clicked height within that column, so the
    /// reading that drew the spike stays reachable at any zoom.
    func inspectTime(near date: Date, secondsPerPoint: Double,
                     heightFraction: Double, kind: TraceKind) -> Date {
        guard secondsPerPoint >= 2 else { return nearest(to: date)?.time ?? date }
        let tolerance = secondsPerPoint * 1.25
        let first = rows.lowerBound(date.addingTimeInterval(-tolerance), by: \.time)
        let (low, high) = scale(kind)
        var best = date
        var distance = Double.infinity
        for sample in rows[first...] {
            let offset = sample.time.timeIntervalSince(date)
            if offset > tolerance { break }
            let fraction: Double
            if kind == .router && sample.usableProbe && sample.probe == .timeout {
                fraction = 1
            } else if let value = kind.value(sample) {
                fraction = (value - low) / (high - low)
            } else { continue }
            let score = abs(heightFraction - fraction) + abs(offset / secondsPerPoint) * 0.02
            if score < distance { best = sample.time; distance = score }
        }
        return best
    }
}
