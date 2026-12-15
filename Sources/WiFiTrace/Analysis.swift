import Foundation

/// A snapshot for the Clues window. The sampler shares only the noise step rule.
struct Analysis: Sendable {
    enum Kind: String, Sendable {
        case louder = "Noise rose"
        case quieter = "Noise fell"
        case delay = "Router stall"
        case offline = "Wi-Fi connection lost"
        case mark = "Your marker"

        var symbol: String {
            switch self {
            case .louder: "arrow.up.right"
            case .quieter: "arrow.down.right"
            case .delay: "clock.badge.exclamationmark"
            case .offline: "wifi.slash"
            case .mark: "flag.fill"
            }
        }
        var plural: String {
            switch self {
            case .louder: "noise increases"
            case .quieter: "noise decreases"
            case .delay: "router stalls"
            case .offline: "connection losses"
            case .mark: "markers"
            }
        }
    }

    struct Incident: Identifiable, Sendable {
        struct ID: Hashable, Sendable { let time: Date; let kind: Kind }
        let kind: Kind
        let sample: Sample
        let end: Date
        let detail: String
        let nearby: [ActivityEvent]
        let launches: [ProcessEvent]
        let timeout: Date?
        let load: [String]
        let activityCovered: Bool
        var time: Date { sample.time }
        var id: ID { ID(time: time, kind: kind) }
        var closestEvents: [ActivityEvent] {
            guard nearby.count > 5 else { return nearby }
            return nearby.sorted { left, right in
                let a = abs(left.time.timeIntervalSince(time)), b = abs(right.time.timeIntervalSince(time))
                if a != b { return a < b }
                if left.time != right.time { return left.time < right.time }
                return left.description < right.description
            }.prefix(5).sorted { $0.time < $1.time }
        }
    }

    let rows: [Sample]
    let incidents: [Incident]
    let events: [ActivityEvent]
    let processStarts: [ProcessEvent]
    let apps: [AppLead]
    let updateSchedule: UpdateSchedule?
    let pattern: PatternReport?
    let repeated: [String]
    let first: Date?
    let last: Date?
    let hasActivity: Bool

    init(_ rows: [Sample], lookBack: Int = 20) {
        self.rows = rows
        let window = TimeInterval(lookBack)
        first = rows.first?.time
        last = rows.last?.time
        hasActivity = rows.contains { $0.activity != nil }
        var log = [ActivityEvent]()
        var cases = [Incident]()
        let starts = rows.flatMap { $0.activity?.evidence?.starts ?? [] }.sorted { $0.time < $1.time }
        processStarts = starts.reversed()
        var preceding = 0, following = 0

        // Windows cannot bridge sleep, pause or a gap in the capture.
        func incident(_ kind: Kind, _ i: Int, _ j: Int, _ detail: String, timeout: Date? = nil) {
            let start = rows[i].time
            let end = rows[j].time
            var a = i, b = j
            while a > 0, start.timeIntervalSince(rows[a-1].time) <= window,
                  rows[a].time.timeIntervalSince(rows[a-1].time) < 5.5 { a -= 1 }
            while b + 1 < rows.count, rows[b+1].time.timeIntervalSince(end) <= 10,
                  rows[b+1].time.timeIntervalSince(rows[b].time) < 5.5 { b += 1 }
            let lower = max(rows[a].time.addingTimeInterval(-2), start.addingTimeInterval(-window))
            let upper = min(rows[b].time, end.addingTimeInterval(10))
            while preceding < log.count, log[preceding].time < lower { preceding += 1 }
            following = max(following, preceding)
            while following < log.count, log[following].time <= upper { following += 1 }
            // Overlapping incidents can end in a different order than they start.
            let nearby = log[preceding..<following].prefix { $0.time <= upper }.filter {
                !($0.kind == .marker && kind == .mark && $0.time == start)
            }
            let before = starts.lowerBound(max(lower, start.addingTimeInterval(-5)), by: \.time)
            let launches = starts[before...].prefix { $0.time <= start }
            let covered = start.timeIntervalSince(rows[a].time) >= window - 4
                && rows[a...i].allSatisfy { $0.activity != nil }
            cases.append(Incident(kind: kind, sample: rows[i], end: end, detail: detail, nearby: nearby,
                                  launches: Array(launches),
                                  timeout: timeout, load: Self.loadSummary(rows, start: a, at: i, end: j),
                                  activityCovered: covered))
        }

        for (i, row) in rows.enumerated() {
            log.append(contentsOf: row.changes(after: i == 0 ? nil : rows[i-1]))
        }
        log.sort { $0.time < $1.time }
        let stalls = RouterStall.find(in: rows)
        var stallIndex = 0, noiseEnd = 0
        for (i, row) in rows.enumerated() {
            if stallIndex < stalls.count, stalls[stallIndex].first == i {
                let stall = stalls[stallIndex]
                var items = [String]()
                if stall.missing > 0 {
                    items.append("\(stall.missing) " + (stall.missing == 1 ? "timeout" : "timeouts"))
                }
                if stall.peak > 0 { items.append("\(Sample.ms(stall.peak)) ms peak reply") }
                if let n = row.radio.noise { items.append("\(n) dBm at onset") }
                incident(.delay, i, stall.last, items.joined(separator: " · "), timeout: stall.timeout)
                stallIndex += 1
            }

            // Require three fairly stable preceding samples and two readings
            // beyond the threshold. A single spike remains visible on the chart.
            if i >= noiseEnd, let step = Self.noiseStep(in: rows, at: i) {
                noiseEnd = step.end + 1
                let change = "\(step.before) → \(step.after) dBm · \(abs(step.after-step.before)) dB \(step.after > step.before ? "noisier" : "quieter")"
                incident(step.after > step.before ? .louder : .quieter, i, step.end, change)
            }
            if i > 0, row.time.timeIntervalSince(rows[i-1].time) < 5.5,
               rows[i-1].radio.state == .connected, [.disconnected, .off].contains(row.radio.state) {
                incident(.offline, i, i, row.radio.connectionLabel)
            }
            if row.marked {
                let n = row.radio.noise.map { "\($0) dBm · " } ?? ""
                incident(.mark, i, i, n + "Router " + row.delayDescription)
            }
        }
        events = log.reversed()
        incidents = cases.reversed()
        pattern = PatternReport.find(in: rows, stalls: stalls)
        updateSchedule = UpdateSchedule(rows: rows, stalls: stalls)
        let requests = rows.flatMap { $0.activity?.evidence?.requests ?? [] }.sorted { $0.time < $1.time }
        apps = AppLead.collect(in: rows, incidents: incidents, starts: starts, requests: requests,
                               events: events, pattern: pattern, updates: updateSchedule)
        repeated = Self.associations(cases, events: log, lookBack: lookBack)
    }

    static func noiseStep(in rows: [Sample], at i: Int) -> (before: Int, after: Int, end: Int)? {
        guard i >= 3, i + 1 < rows.count,
              let a = rows[i-3].radio.noise, let b = rows[i-2].radio.noise, let c = rows[i-1].radio.noise,
              let n = rows[i].radio.noise, let next = rows[i+1].radio.noise,
              max(a,b,c) - min(a,b,c) <= 5, abs(n - c) >= 3,
              rows[i+1].time.timeIntervalSince(rows[i-3].time) <= 12,
              (i-2...i+1).allSatisfy({ rows[$0].time.timeIntervalSince(rows[$0-1].time) < 5.5 }) else { return nil }
        let local = [a,b,c].sorted()[1]
        guard min(n,next) >= local + 8 || max(n,next) <= local - 8 else { return nil }
        // A display link can take several seconds to settle. Include nearby
        // samples from the same level, without spanning a gap or another step.
        var earlier = [a,b,c]
        for k in stride(from: i-4, through: max(0, i-7), by: -1) {
            guard let value = rows[k].radio.noise, abs(value - local) <= 5,
                  rows[k+1].time.timeIntervalSince(rows[k].time) < 5.5 else { break }
            earlier.append(value)
        }
        let baseline = earlier.sorted()[earlier.count / 2]
        let before = abs(n - baseline) >= 8 && abs(next - baseline) >= 8 ? baseline : local
        var settled = [n,next], end = i+1
        while end+1 < rows.count && end < i+5 {
            guard let value = rows[end+1].radio.noise, rows[end+1].time.timeIntervalSince(rows[end].time) < 5.5,
                  (n > local ? value >= local + 8 : value <= local - 8) else { break }
            end += 1
            settled.append(value)
            let tail = settled.suffix(3).sorted()
            if tail[2] - tail[0] <= 3 {
                return (before, tail[1], end)
            }
        }
        return (before, settled.sorted()[settled.count/2], end)
    }

    private static func associations(_ incidents: [Incident], events: [ActivityEvent], lookBack: Int) -> [String] {
        // Count distinct instances of a preceding event. Never use later events
        // or a single launch near two incidents as evidence of repetition.
        struct Key: Hashable { let kind: Kind; let name: String; let needsActivity: Bool }
        var lastUse = [Key: Date](), hits = [Key: Int](), totals = [Kind: Int](), seen = [String: Int]()
        var covered = [Kind: Int]()
        for event in events { seen[event.description, default: 0] += 1 }
        for item in incidents {
            totals[item.kind, default: 0] += 1
            if item.activityCovered { covered[item.kind, default: 0] += 1 }
            var used = Set<String>()
            for event in item.nearby.reversed() where event.time <= item.time && event.kind != .marker {
                if event.kind == .scanResults || event.kind == .scanRequest { continue }
                let privateEvent = event.kind != .screen && event.kind != .channel
                if privateEvent && !item.activityCovered { continue }
                let key = Key(kind: item.kind, name: event.description, needsActivity: privateEvent)
                guard used.insert(key.name).inserted, lastUse[key] != event.time else { continue }
                lastUse[key] = event.time
                hits[key, default: 0] += 1
            }
        }
        return hits.filter { $0.value >= 2 }.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key.name < $1.key.name
        }.prefix(5).map { key, count in
            let denominator = key.needsActivity ? covered[key.kind, default: 0] : totals[key.kind, default: 0]
            let qualifier = key.needsActivity ? " with activity data" : ""
            return "\(key.name) within \(lookBack) s before or at the start of \(count) of \(denominator) \(key.kind.plural)\(qualifier). Observed \(seen[key.name, default: 0]) times overall."
        }
    }

    private static func loadSummary(_ rows: [Sample], start: Int, at: Int, end: Int) -> [String] {
        let recent = rows[at...end].compactMap { $0.activity?.workload }
        let prior = rows[start..<at].compactMap { $0.activity?.workload }
        var details = [String]()
        if let busiest = recent.max(by: { ($0.cpuPercent ?? 0) < ($1.cpuPercent ?? 0) }),
           let label = busiest.cpuLabel {
            let old = prior.flatMap(\.leaders).filter { $0.name == busiest.cpuName }.map(\.percent)
            let previous = old.max().map { " · earlier peak \(Int($0.rounded()))%" } ?? ""
            details.append("Top CPU  \(label)" + previous)
            var other = [String: Double]()
            for entry in recent.flatMap(\.leaders) where entry.name != busiest.cpuName && entry.percent >= 10 {
                other[entry.name] = max(entry.percent, other[entry.name] ?? 0)
            }
            let names = other.sorted { $0.value > $1.value }.prefix(2).map { "\(ActivityEvent.label($0.key)) \(Int($0.value.rounded()))%" }
            if !names.isEmpty { details.append("Also active  " + names.joined(separator: " · ")) }
        }
        for (direction, key) in [("Download", \Sample.receivedPerSecond), ("Upload", \Sample.sentPerSecond)] {
            guard let peak = rows[at...end].compactMap({ $0[keyPath: key] }).max() else { continue }
            let rates = rows[start..<at].compactMap { $0[keyPath: key] }.sorted()
            let typical = rates.count >= 4 ? rates[rates.count / 2] : nil
            let jump = typical.map { peak >= 1_000_000 && peak >= 4 * $0 } ?? false
            let before = typical.map { " · earlier median " + Workload.rate($0) } ?? ""
            details.append("\(direction)\(jump ? " rose" : "")  \(Workload.rate(peak))" + before)
        }
        return details
    }
}
