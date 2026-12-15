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
    let p95: Double?
    let timeoutCount: Int
    let attempts: Int
    let noiseCount: Int

    init(_ samples: [Sample]) {
        count = samples.count
        let noise = samples.compactMap { $0.radio.noise.map(Double.init) }.sorted()
        let replies = samples.compactMap(\.latency).sorted()
        noiseCount = noise.count
        medianNoise = Self.percentile(noise, fraction: 0.5)
        p95 = Self.percentile(replies, fraction: 0.95)
        timeoutCount = samples.reduce(0) { $0 + ($1.probe == .timeout ? 1 : 0) }
        attempts = replies.count + timeoutCount
    }

    private static func percentile(_ sorted: [Double], fraction: Double) -> Double? {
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
    let rows: [Sample]
    let start: Date
    let end: Date
    let external: Summary
    let builtIn: Summary
    let events: [Event]
    let timeoutCount: Int
    var duration: TimeInterval { end.timeIntervalSince(start) }

    init(_ rows: [Sample] = [], end: Date = Date(), span: TimeInterval = 300, fixedRange: Bool = false) {
        self.rows = rows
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
            if sample.probe == .timeout && index >= timeoutEnd {
                timeoutEnd = index + 1
                while timeoutEnd < rows.count,
                      rows[timeoutEnd].probe == .timeout,
                      rows[timeoutEnd].time.timeIntervalSince(rows[timeoutEnd - 1].time) < 5.5 {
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
        events = changes.reversed()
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
}
