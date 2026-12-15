import Foundation

/// A log entry can establish who requested a scan. Everything else is a
/// candidate, scored in distinct paired windows rather than raw event counts.
struct PatternReport: Sendable {
    enum Source: String, Sendable {
        case request = "Scan requester"
        case start = "Process started"
        case cpu = "Busy process"
        case app = "App opened"
        case device = "Device change"
    }

    struct Clue: Sendable, Equatable {
        let source: Source
        let label: String
        let matches: Int
        let controls: Int
        let compared: Int
        let withUpdates: Int
        let updateWindows: Int
        var quietStarts = 0
        var quietWithUpdates = 0
        var beforeFirstUpdate = 0

        var orderDetail: String? {
            guard source == .start, withUpdates > 0 else { return nil }
            return "Started before the first Wi-Fi update in \(beforeFirstUpdate) of \(withUpdates) matches."
        }

        var scanDetail: String? {
            guard updateWindows > 0 else { return nil }
            var detail = "New Wi-Fi results near \(withUpdates) of \(updateWindows) matching stalls"
            if quietStarts > 0 {
                detail += " and \(quietWithUpdates) of \(quietStarts) other starts with normal router replies"
            }
            return detail + "."
        }

        var detail: String {
            if source == .request {
                return "\(matches) matching " + (matches == 1 ? "stall" : "stalls") + " in the Wi-Fi request log"
            }
            return "\(matches) of \(compared) stalls · \(controls) of \(compared) comparison windows"
        }
    }

    let rhythm: Recurrence
    let candidates: [Clue]
    let requesters: [Clue]
    let resultUpdates: Comparison
    let handoffs: Comparison
    let processPairs: Int
    let hasRecordingContext: Bool

    func summary(includeNames: Bool = false) -> String {
        let format = ISO8601DateFormatter()
        var lines = [
            "WiFiTrace · \(rhythm.supported ? "Repeating" : "Possible recurring") router \(rhythm.symptom) · about every \(rhythm.interval)",
            "\(rhythm.count) groups · \(format.string(from: rhythm.start)) to \(format.string(from: rhythm.end))",
            "After the first three groups, \(rhythm.expected.hits) of \(rhythm.expected.measured) measured predictions and \(rhythm.between.hits) of \(rhythm.between.measured) comparisons had \(rhythm.symptom).",
            "Windows last \(rhythm.windowSeconds) seconds. \(rhythm.expected.gaps) predictions and \(rhythm.between.gaps) comparisons lacked coverage."
        ]
        if resultUpdates.measured > 0 {
            lines.append("New Wi-Fi results around \(resultUpdates.hits) of \(resultUpdates.measured) stalls and \(resultUpdates.controls) of \(resultUpdates.measured) comparisons.")
        }
        if handoffs.measured > 0 {
            lines.append("Access-point changes around \(handoffs.hits) of \(handoffs.measured) stalls and \(handoffs.controls) of \(handoffs.measured) comparisons.")
        }
        for item in requesters + candidates {
            let name = includeNames ? " · " + item.label : ""
            lines.append(item.source.rawValue + name + " · " + item.detail)
            if let detail = item.scanDetail { lines.append(detail) }
            if let detail = item.orderDetail { lines.append(detail) }
        }
        if !includeNames { lines.append("Process and device names omitted.") }
        lines.append("Timing does not prove causation. Change one suspected trigger with approval, keep location and workload steady, and compare at least three cycles before and after.")
        return lines.joined(separator: "\n")
    }

    struct Comparison: Sendable {
        var measured = 0
        var hits = 0
        var controls = 0

        mutating func record(_ current: Bool?, _ other: Bool?) {
            guard let current, let other else { return }
            measured += 1
            if current { hits += 1 }
            if other { controls += 1 }
        }
    }

    static func find(in rows: [Sample], stalls: [RouterStall]? = nil) -> Self? {
        guard let rhythm = Recurrence.find(in: rows, stalls: stalls ?? RouterStall.find(in: rows)) else {
            return nil
        }
        return Self(rhythm: rhythm, rows: rows)
    }

    private struct Key: Hashable {
        let label: String
        let source: Source
    }
    private struct Counts {
        var on = 0, off = 0, withUpdates = 0, updateWindows = 0
        var beforeFirstUpdate = 0
    }

    private struct Window {
        var sources = Set<Source>()
        var labels = Set<Key>()
        var firstStarts = [Key: Date]()
        var firstUpdate: Date?
        var updates: Bool?
        var handoffs: Bool?

        init(rows: [Sample], at center: Date, period: TimeInterval) {
            let lead = Recurrence.lead(period)
            let from = center.addingTimeInterval(-lead), until = center.addingTimeInterval(3 * lead)
            guard let first = rows.first, let last = rows.last, first.time <= from, last.time >= until,
                  Recurrence.covered(rows, from: from, until: until) else { return }
            let start = rows.lowerBound(from, by: \.time)
            let end = rows.lowerBound(until, by: \.time)
            let group = rows[start..<end]
            let active = group.allSatisfy { $0.activity != nil }
            let available = group.allSatisfy { $0.activity?.evidence?.starts != nil }
            if active {
                sources.formUnion([.app, .device])
                if group.allSatisfy({ $0.activity?.workload != nil }) { sources.insert(.cpu) }
            }
            if available { sources.insert(.start) }
            let notifications = rows[start...end]
            let updatesCovered = notifications.allSatisfy { $0.activity?.evidence?.updates != nil }
            if notifications.allSatisfy({ $0.activity?.evidence?.handoffs != nil }) { handoffs = false }

            // Samples drain events that occurred since the previous reading.
            // Include the first following sample, filtering on actual event time.
            for i in start..<min(rows.count, end + 1) {
                guard let activity = rows[i].activity else { continue }
                if let evidence = activity.evidence {
                    if updatesCovered {
                        for time in evidence.updates ?? [] where from <= time && time < until {
                            firstUpdate = min(firstUpdate ?? time, time)
                        }
                    }
                    if handoffs != nil && (evidence.handoffs ?? []).contains(where: { from <= $0 && $0 < until }) {
                        handoffs = true
                    }
                    for event in evidence.starts ?? [] where from <= event.time && event.time <= center {
                        let key = Key(label: event.label, source: .start)
                        labels.insert(key)
                        firstStarts[key] = min(firstStarts[key] ?? event.time, event.time)
                    }
                }
                for event in activity.events where from <= event.time && event.time <= center {
                    switch event.kind {
                    case .launch: labels.insert(Key(label: event.name, source: .app))
                    case .usbConnected, .usbDisconnected, .power, .mount, .unmount,
                         .audioConnected, .audioDisconnected, .audioInput, .audioOutput,
                         .bluetoothConnected, .bluetoothDisconnected:
                        labels.insert(Key(label: event.description, source: .device))
                    default: break
                    }
                }
                if rows[i].time <= center {
                    for use in activity.workload?.leaders ?? [] where use.percent >= 25 {
                        labels.insert(Key(label: use.name, source: .cpu))
                    }
                }
            }
            if updatesCovered { updates = firstUpdate != nil }
        }
    }

    private init(rhythm: Recurrence, rows: [Sample]) {
        self.rhythm = rhythm
        hasRecordingContext = rows.contains { $0.activity != nil }
        var pairs = [Source: Int](), counts = [Key: Counts]()
        var scans = Comparison(), aps = Comparison()
        var logged = [String: Int]()
        // A log check arrives later than the sample that triggered it.
        let requests = rows.flatMap { $0.activity?.evidence?.requests ?? [] }.sorted { $0.time < $1.time }
        var usedRequests = Set<ProcessEvent>()
        for time in rhythm.matches {
            let on = Window(rows: rows, at: time, period: rhythm.period)
            let off = Window(rows: rows, at: time.addingTimeInterval(-rhythm.period / 2), period: rhythm.period)
            let comparable = on.sources.intersection(off.sources)
            for source in comparable { pairs[source, default: 0] += 1 }
            for key in on.labels where comparable.contains(key.source) {
                counts[key, default: Counts()].on += 1
                if on.updates != nil { counts[key]?.updateWindows += 1 }
                if let update = on.firstUpdate {
                    counts[key]?.withUpdates += 1
                    if let start = on.firstStarts[key], start < update {
                        counts[key]?.beforeFirstUpdate += 1
                    }
                }
            }
            for key in off.labels where comparable.contains(key.source) {
                counts[key, default: Counts()].off += 1
            }
            scans.record(on.updates, off.updates)
            aps.record(on.handoffs, off.handoffs)

            let from = time.addingTimeInterval(-5)
            let index = requests.lowerBound(from, by: \.time)
            var seen = Set<String>()
            for request in requests[index...] {
                if request.time > time.addingTimeInterval(10) { break }
                if usedRequests.insert(request).inserted && seen.insert(request.label).inserted {
                    logged[request.label, default: 0] += 1
                }
            }
        }
        resultUpdates = scans
        handoffs = aps
        processPairs = pairs[.start, default: 0]
        requesters = logged.map {
            Clue(source: .request, label: $0.key, matches: $0.value, controls: 0, compared: 0,
                 withUpdates: 0, updateWindows: 0)
        }.sorted { $0.matches != $1.matches ? $0.matches > $1.matches : $0.label < $1.label }
        let eligible = counts.compactMap { key, count -> Clue? in
            let n = pairs[key.source, default: 0]
            // Repeated starts must be substantially more common before the
            // incident than at the same offset between incidents.
            guard count.on >= 2, count.on - count.off >= 2, count.on * 2 >= n,
                  Double(count.on - count.off) >= 0.30 * Double(n) else { return nil }
            return Clue(source: key.source, label: key.label, matches: count.on, controls: count.off,
                        compared: n, withUpdates: count.withUpdates, updateWindows: count.updateWindows,
                        beforeFirstUpdate: count.beforeFirstUpdate)
        }
        var selected = Array(eligible.sorted {
            let a = $0.matches - $0.controls, b = $1.matches - $1.controls
            if a != b { return a > b }
            if $0.withUpdates != $1.withUpdates { return $0.withUpdates > $1.withUpdates }
            if $0.source != $1.source { return $0.source == .start || ($1.source != .start && $0.source.rawValue < $1.source.rawValue) }
            if $0.beforeFirstUpdate != $1.beforeFirstUpdate { return $0.beforeFirstUpdate > $1.beforeFirstUpdate }
            return $0.label < $1.label
        }.prefix(5))
        Self.compareOtherStarts(in: rows, period: rhythm.period, clues: &selected)
        candidates = selected
    }

    // A scheduled helper may also do unrelated work more often than the
    // observed stalls. Halfway comparisons can miss every one of those runs.
    private static func compareOtherStarts(in rows: [Sample], period: TimeInterval, clues: inout [Clue]) {
        let indices = Dictionary(uniqueKeysWithValues: clues.indices.compactMap { i in
            clues[i].source == .start ? (clues[i].label, i) : nil
        })
        guard !indices.isEmpty, let first = rows.first, let last = rows.last else { return }
        let lead = Recurrence.lead(period)
        var next = [Int: Date]()
        for row in rows {
            guard let starts = row.activity?.evidence?.starts else { continue }
            for event in starts {
                guard let i = indices[event.label], event.time >= (next[i] ?? .distantPast) else { continue }
                let from = event.time.addingTimeInterval(-lead)
                let until = event.time.addingTimeInterval(3 * lead)
                // Collapse repeated launches into disjoint windows, even if a
                // burst straddles the first slow probe.
                next[i] = until.addingTimeInterval(lead)
                guard first.time <= from, last.time >= until,
                      Recurrence.covered(rows, from: from, until: until) else { continue }
                let a = rows.lowerBound(from, by: \.time), b = rows.lowerBound(until, by: \.time)
                guard !rows[a..<b].contains(where: \.slowProbe),
                      rows[a...b].allSatisfy({ $0.activity?.evidence?.updates != nil }) else { continue }
                clues[i].quietStarts += 1
                if rows[a...b].contains(where: { row in
                    (row.activity?.evidence?.updates ?? []).contains { from <= $0 && $0 < until }
                }) { clues[i].quietWithUpdates += 1 }
            }
        }
    }
}
