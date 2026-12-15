import Foundation

/// Learn a period from three distinct incidents. Test later occurrences
/// against equally long windows halfway between predictions, using only
/// earlier observations to position each pair.
struct Recurrence: Sendable {
    struct Score: Sendable, Equatable {
        var hits = 0
        var measured = 0
        var gaps = 0
        var rate: Double { measured > 0 ? Double(hits) / Double(measured) : 0 }

        mutating func add(covered: Bool, hit: Bool) {
            guard covered else { gaps += 1; return }
            measured += 1
            if hit { hits += 1 }
        }
    }

    enum Signal: Sendable {
        case stall, timeout, launch, results

        func available(_ row: Sample) -> Bool {
            switch self {
            case .stall, .timeout: row.usableProbe
            case .launch: row.activity?.evidence?.starts != nil
            case .results: row.activity?.evidence?.updates != nil
            }
        }
    }
    private let signal: Signal
    var timeoutsOnly: Bool { signal == .timeout }
    private(set) var period: TimeInterval
    private(set) var matches: [Date]
    private(set) var expected = Score()
    private(set) var between = Score()
    private(set) var next: Date?

    var start: Date { matches[0] }
    var end: Date { matches[matches.count - 1] }
    var count: Int { matches.count }
    var interval: String {
        let seconds = Int(period.rounded()), mins = Int((period / 60).rounded())
        return mins > 0 && abs(seconds - 60 * mins) <= 5 ? "\(mins) min" : "\(seconds) s"
    }
    var symptom: String {
        switch signal {
        case .timeout: "timeouts"
        case .stall: "stalls"
        case .launch: "launch groups"
        case .results: "Wi-Fi result groups"
        }
    }
    var supported: Bool {
        expected.hits >= 2 && between.measured >= 2 &&
            expected.rate >= 0.6 && expected.rate - between.rate >= 0.3
    }
    var windowSeconds: Int { Int((4 * Self.lead(period)).rounded()) }

    static func find(in rows: [Sample], stalls: [RouterStall]) -> Self? {
        guard stalls.count >= 3 else { return nil }
        let timeouts = stalls.compactMap(\.timeout)
        let narrow = search(times: timeouts, rows: rows, signal: .timeout)
        if timeouts.count == stalls.count { return narrow }
        let broad = search(times: stalls.map { rows[$0.first].time }, rows: rows, signal: .stall)
        guard let narrow else { return broad }
        // Prefer a specific repeating timeout over a similar, noisier pattern
        // that also counts isolated spikes in latency.
        guard let broad, broad.rank > narrow.rank else { return narrow }
        return broad
    }

    static func launches(_ dates: [Date], in rows: [Sample]) -> Self? {
        guard dates.count >= 5 else { return nil }
        let run = search(times: dates, rows: rows, signal: .launch)
        return run?.supported == true ? run : nil
    }

    static func resultUpdates(in rows: [Sample]) -> Self? {
        var dates = [Date]()
        for row in rows {
            guard let updates = row.activity?.evidence?.updates, !updates.isEmpty else { continue }
            for time in updates.sorted() where time.timeIntervalSince(dates.last ?? .distantPast) >= 12 {
                dates.append(time)
            }
        }
        guard dates.count >= 5 else { return nil }
        let run = search(times: dates, rows: rows, signal: .results)
        return run?.supported == true ? run : nil
    }

    private var rank: Int {
        let reliability = supported ? (next == nil ? 2 : 3) : (next == nil ? 0 : 1)
        return reliability * 100_000 + count - between.hits
    }

    private static func search(times: [Date], rows: [Sample], signal: Signal) -> Self? {
        guard times.count >= 3, let latest = rows.last else { return nil }
        var best: Self?
        // Don't walk a long successful run again from each of its members.
        var visited = Set<Int>()
        for i in 0..<(times.count - 2) where !visited.contains(i) {
            // Let an unrelated event fall between any two observations of the seed.
            for (middle, last) in [(1, 2), (1, 3), (2, 3)] where i + last < times.count {
                let t0 = times[i], t1 = times[i + middle], t2 = times[i + last]
                let first = t1.timeIntervalSince(t0), second = t2.timeIntervalSince(t1)
                let estimate = (first + second) / 2
                guard (20...1800).contains(estimate),
                      abs(first - second) <= min(12, max(5, estimate * 0.04)) else { continue }
                var run = Self(signal: signal, period: estimate, matches: [t0, t1, t2])
                var hits = [i, i + middle, i + last]
                run.follow(times: times, rows: rows, latest: latest, hits: &hits)
                if run.supported || run.matches.count >= 8 {
                    // Preserve the last two seeds for a possible change in period.
                    visited.formUnion(hits.dropLast(2))
                }
                // A coincidental triple followed by two misses is not a pattern.
                if !run.supported && run.expected.measured >= 2 && run.expected.hits == 0 { continue }
                if run.between.measured >= 3 && run.expected.measured >= 3 &&
                    run.expected.rate - run.between.rate < 0.3 { continue }
                if best == nil || run.rank >= best!.rank { best = run }
            }
        }
        return best
    }

    /// Keep adjacent windows disjoint even for the shortest supported interval.
    static func lead(_ period: TimeInterval) -> TimeInterval { min(5, period * 0.1) }

    private mutating func follow(times: [Date], rows: [Sample], latest: Sample, hits: inout [Int]) {
        let source = signal
        var cycle = 3, missed = 0, unmeasured = 0
        while true {
            let target = start.addingTimeInterval(Double(cycle) * period)
            let pre = Self.lead(period), post = 3 * pre
            if target.addingTimeInterval(post) > latest.time {
                if source.available(latest) && latest.time.timeIntervalSince(end) < 1.6 * period {
                    next = target
                }
                break
            }

            func check(_ date: Date) -> (covered: Bool, index: Int?) {
                let from = date.addingTimeInterval(-pre), until = date.addingTimeInterval(post)
                let index = times.lowerBound(from, by: \.self)
                let hit = index < times.count && times[index] < until ? index : nil
                let coverage = Self.covered(rows, from: from, until: until, signal: source)
                return (coverage, hit)
            }
            let test = check(target)
            let control = check(target.addingTimeInterval(-period / 2))
            expected.add(covered: test.covered, hit: test.index != nil)
            between.add(covered: control.covered, hit: control.index != nil)
            // Avoid extrapolating every unverified seed through a sparse file.
            unmeasured = test.covered ? 0 : unmeasured + 1
            if unmeasured >= 12 && !supported { break }

            if let index = test.index, test.covered {
                let observed = times[index]
                // Re-estimate only after scoring this window. A fixed extrapolation
                // of a two-second sample clock otherwise drifts over a long recording.
                period = min(1800, max(20, observed.timeIntervalSince(start) / Double(cycle)))
                matches.append(observed)
                hits.append(index)
                missed = 0
            } else if test.covered {
                missed += 1
                if missed >= 2 { break }
            }
            cycle += 1
        }
    }

    static func covered(_ rows: [Sample], from: Date, until: Date, signal: Signal = .stall) -> Bool {
        let first = rows.lowerBound(from, by: \.time)
        var previous = from, count = 0
        for row in rows[first...] {
            if row.time >= until { break }
            guard signal.available(row), row.time.timeIntervalSince(previous) <= 4.2 else { return false }
            previous = row.time
            count += 1
        }
        return until.timeIntervalSince(previous) <= 4.2 &&
            Double(count) >= ceil(until.timeIntervalSince(from) * 0.35 - 0.001)
    }
}
