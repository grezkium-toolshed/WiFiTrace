import Foundation

/// Result delivery may keep a regular schedule even when the link is healthy.
/// Use that independent clock to compare the same activity across setups.
struct UpdateSchedule: Sendable {
    struct Launch: Sendable {
        let owner: String
        let name: String
        let matches: Int
        let comparisons: Int
        let measured: Int

        var detail: String {
            "Started before \(matches) of \(measured) Wi-Fi result groups and \(comparisons) of \(measured) comparisons."
        }
    }

    struct Setup: Sendable {
        var groups = 0
        var stalled = 0
        var timedOut = 0
        mutating func add(stall: Bool, timeout: Bool) {
            groups += 1
            if stall { stalled += 1 }
            if timeout { timedOut += 1 }
        }
    }

    let rhythm: Recurrence
    let launches: [Launch]
    private(set) var external = Setup()
    private(set) var builtIn = Setup()
    var skipped: Int { rhythm.count - external.groups - builtIn.groups }

    private struct Key: Hashable {
        let owner: String
        let name: String
    }

    init?(rows: [Sample], stalls: [RouterStall]) {
        guard let run = Recurrence.resultUpdates(in: rows),
              let first = rows.first, let last = rows.last else { return nil }
        rhythm = run
        let lead = Recurrence.lead(run.period)
        var on = [Key: Int](), off = [Key: Int](), measured = 0
        var stallIndex = 0

        // Include the first following sample, which drains late observations.
        func preceding(_ date: Date) -> Set<Key>? {
            let from = date.addingTimeInterval(-lead)
            let until = date.addingTimeInterval(3 * lead)
            guard from >= first.time, until <= last.time,
                  Recurrence.covered(rows, from: from, until: until, signal: .launch) else { return nil }
            let a = rows.lowerBound(from, by: \.time), b = rows.lowerBound(date, by: \.time)
            var found = Set<Key>()
            for row in rows[a...min(rows.count - 1, b + 1)] {
                for event in row.activity?.evidence?.starts ?? [] where from <= event.time && event.time < date {
                    found.insert(Key(owner: event.parent ?? event.name, name: event.name))
                }
            }
            return found
        }

        for time in run.matches {
            if let current = preceding(time), let other = preceding(time.addingTimeInterval(-run.period / 2)) {
                measured += 1
                for item in current { on[item, default: 0] += 1 }
                for item in other { off[item, default: 0] += 1 }
            }

            let from = time.addingTimeInterval(-lead), until = time.addingTimeInterval(3 * lead)
            guard first.time <= from, last.time >= until,
                  Recurrence.covered(rows, from: from, until: until),
                  Recurrence.covered(rows, from: from, until: until, signal: .results) else { continue }
            let a = rows.lowerBound(from, by: \.time), b = rows.lowerBound(until, by: \.time)
            let window = rows[a..<b]
            guard let channel = window.first?.radio.channel, let band = window.first?.radio.band,
                  window.allSatisfy({ $0.radio.channel == channel && $0.radio.band == band }),
                  !rows[a...b].contains(where: { row in
                      (row.activity?.evidence?.handoffs ?? []).contains { from <= $0 && $0 < until }
                  }) else { continue }
            while stallIndex < stalls.count && rows[stalls[stallIndex].last].time < from { stallIndex += 1 }
            let stalled = stallIndex < stalls.count && rows[stalls[stallIndex].first].time < until
            let timeout = window.contains { $0.probe == .timeout }
            if window.allSatisfy({ $0.displays?.activeExternal == true }) {
                external.add(stall: stalled, timeout: timeout)
            } else if window.allSatisfy({ $0.displays?.activeExternal == false && $0.displays?.builtIn == true }) {
                builtIn.add(stall: stalled, timeout: timeout)
            }
        }

        let matches = on.compactMap { key, count -> Launch? in
            let control = off[key, default: 0]
            guard count - control >= 2, count * 2 >= measured,
                  Double(count - control) >= 0.30 * Double(measured) else { return nil }
            return Launch(owner: key.owner, name: key.name, matches: count, comparisons: control, measured: measured)
        }
        launches = Array(matches.sorted {
            let a = $0.matches - $0.comparisons, b = $1.matches - $1.comparisons
            if a != b { return a > b }
            return ($0.owner, $0.name) < ($1.owner, $1.name)
        }.prefix(5))
    }

    func summary(includeNames: Bool = false) -> String {
        var lines = ["Wi-Fi result updates · \(rhythm.count) groups about every \(rhythm.interval)."]
        for (label, setup) in [("External active", external), ("Built-in only", builtIn)] where setup.groups > 0 {
            lines.append("\(label) · \(setup.stalled) of \(setup.groups) groups with stalls, \(setup.timedOut) with timeouts.")
        }
        if skipped > 0 { lines.append("\(skipped) groups excluded from display comparison.") }
        lines.append("Location, access point and workload may also differ between groups.")
        for launch in launches {
            let label = includeNames ? (launch.owner == launch.name ? launch.name : launch.owner + " → " + launch.name) : "Process"
            lines.append(label + " · " + launch.detail)
        }
        return lines.joined(separator: "\n")
    }
}
