import Foundation
import Observation

enum InvestigationPane: String, CaseIterable {
    case apps = "Apps", timings = "Timings", incidents = "Incidents", activity = "Activity"
}

/// Local review choices. A nickname is never used to match two processes.
@MainActor @Observable
final class InvestigationFlags {
    private let defaults: UserDefaults
    private(set) var names: [String: String]
    private(set) var apps: Set<String>
    private(set) var moments: Set<Date>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        names = defaults.dictionary(forKey: "investigationNames") as? [String: String] ?? [:]
        apps = Set(defaults.stringArray(forKey: "flaggedApps") ?? [])
        moments = Set(defaults.array(forKey: "flaggedTimes") as? [Date] ?? [])
    }

    func rename(_ process: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        names[process] = clean.isEmpty || clean == process ? nil : ActivityEvent.label(clean)
        defaults.set(names, forKey: "investigationNames")
    }

    func toggle(app: String) {
        if apps.remove(app) == nil { apps.insert(app) }
        defaults.set(apps.sorted(), forKey: "flaggedApps")
    }

    func toggle(moment: Date) {
        if moments.remove(moment) == nil { moments.insert(moment) }
        defaults.set(moments.sorted(), forKey: "flaggedTimes")
    }

    func prune(before cutoff: Date) {
        guard moments.contains(where: { $0 < cutoff }) else { return }
        moments = moments.filter { $0 >= cutoff }
        defaults.set(moments.sorted(), forKey: "flaggedTimes")
    }

    func clear() {
        names = [:]
        apps = []
        moments = []
        for key in ["flaggedApps", "flaggedTimes", "investigationNames"] { defaults.removeObject(forKey: key) }
    }
}

/// The Apps list is intentionally broader than statistical timing clues.
/// Show one observed overlap immediately, without turning it into a claim.
struct AppLead: Identifiable, Sendable {
    struct Occurrence: Identifiable, Sendable {
        let id: Analysis.Incident.ID
        let detail: String
        let hasResults: Bool
        let logged: Bool
        let started: Bool
    }

    let id: String
    var processes = Set<String>()
    var moments = [AppMoment]()
    var latest: Date? { moments.first?.time }
    var occurrences = [Occurrence]()
    var comparisons = [PatternReport.Clue]()
    var beforeResults = [UpdateSchedule.Launch]()
    var routine: LaunchTiming?
    var order: Int {
        if occurrences.contains(where: \.logged) { return 4 }
        if !comparisons.isEmpty || !beforeResults.isEmpty { return 3 }
        if occurrences.contains(where: { $0.hasResults && $0.started }) { return 2 }
        return occurrences.isEmpty ? 0 : 1
    }

    func matches(_ text: String, alias: String?) -> Bool {
        text.isEmpty || id.localizedCaseInsensitiveContains(text)
            || alias?.localizedCaseInsensitiveContains(text) == true
            || processes.contains { $0.localizedCaseInsensitiveContains(text) }
    }

    static func collect(in rows: [Sample], incidents: [Analysis.Incident], starts: [ProcessEvent],
                        requests: [ProcessEvent], events: [ActivityEvent],
                        pattern: PatternReport?, updates: UpdateSchedule?) -> [AppLead] {
        var leads = [String: AppLead]()
        var owners = [String: String]()
        var bursts = [String: [Date]]()
        func register(_ event: ProcessEvent, as kind: AppMoment.Kind) {
            let name = event.parent ?? event.name
            if leads[name] == nil { leads[name] = AppLead(id: name) }
            if event.name != name { leads[name]?.processes.insert(event.name) }
            leads[name]?.moments.append(AppMoment(event: event, kind: kind))
            owners[event.label] = name
        }
        for start in starts {
            register(start, as: .start)
            let owner = start.parent ?? start.name
            // One scheduled job may launch several workers almost at once.
            if start.time.timeIntervalSince(bursts[owner]?.last ?? .distantPast) >= 12 {
                bursts[owner, default: []].append(start.time)
            }
        }
        for event in events where event.kind == .launch {
            register(ProcessEvent(time: event.time, name: event.name), as: .open)
        }
        for request in requests { register(request, as: .request) }

        struct Evidence {
            var starts = Set<String>()
            var open = false
            var request: String?
            var busy: Int?
        }
        for item in incidents {
            var nearby = [String: Evidence]()
            let earliest = item.time.addingTimeInterval(-5)
            let through = item.time.addingTimeInterval(10)
            for start in item.launches {
                nearby[start.parent ?? start.name, default: Evidence()].starts.insert(start.name)
            }
            for event in item.nearby where event.kind == .launch && event.time >= earliest && event.time <= item.time {
                nearby[event.name, default: Evidence()].open = true
            }
            for cpu in item.sample.activity?.workload?.leaders ?? [] where cpu.percent >= 25 {
                nearby[cpu.name, default: Evidence()].busy = Int(cpu.percent.rounded())
            }
            let first = requests.lowerBound(earliest, by: \.time)
            for request in requests[first...] {
                guard request.time <= through else { break }
                nearby[request.parent ?? request.name, default: Evidence()].request = request.name
            }
            let updates = item.nearby.contains {
                $0.kind == .scanResults && earliest <= $0.time && $0.time <= through
            }
            for (name, evidence) in nearby {
                if leads[name] == nil { leads[name] = AppLead(id: name) }
                var detail = [String]()
                if let request = evidence.request { detail.append("\(request) requested a scan") }
                if evidence.open { detail.append("App opened") }
                if !evidence.starts.isEmpty {
                    let workers = evidence.starts.sorted()
                    let prefix = workers == [name] ? "Process" : workers.prefix(3).joined(separator: ", ")
                    detail.append(prefix + " started" + (workers.count > 3 ? " (+\(workers.count - 3))" : ""))
                }
                if let busy = evidence.busy { detail.append("\(busy)% CPU") }
                leads[name]?.occurrences.append(Occurrence(
                    id: item.id, detail: detail.joined(separator: " · "), hasResults: updates,
                    logged: evidence.request != nil, started: !evidence.starts.isEmpty || evidence.open
                ))
            }
        }
        for clue in pattern?.candidates ?? [] where clue.source != .device {
            let name = owners[clue.label] ?? clue.label
            leads[name, default: AppLead(id: name)].comparisons.append(clue)
        }
        for lead in updates?.launches ?? [] {
            leads[lead.owner, default: AppLead(id: lead.owner)].beforeResults.append(lead)
        }
        let stalls = incidents.reversed().compactMap { $0.kind == .delay ? $0.time : nil }
        for (owner, dates) in bursts where dates.count >= 5 {
            guard let run = Recurrence.launches(dates, in: rows) else { continue }
            leads[owner]?.routine = LaunchTiming(run, rows: rows, stalls: stalls)
        }
        for name in leads.keys {
            guard let moments = leads[name]?.moments, moments.count > 1 else { continue }
            leads[name]?.moments = AppMoment.ordered(moments)
        }
        return leads.values.sorted {
            if $0.order != $1.order { return $0.order > $1.order }
            if $0.occurrences.count != $1.occurrences.count { return $0.occurrences.count > $1.occurrences.count }
            let a = $0.occurrences.first?.id.time ?? $0.latest ?? .distantPast
            let b = $1.occurrences.first?.id.time ?? $1.latest ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
    }
}

/// Score starts independently of the router. A frequent scheduled job may
/// coincide with only a small fraction of its own runs.
struct LaunchTiming: Sendable {
    let rhythm: Recurrence
    private(set) var measured = 0
    private(set) var stalled = 0

    init(_ rhythm: Recurrence, rows: [Sample], stalls: [Date]) {
        self.rhythm = rhythm
        let lead = Recurrence.lead(rhythm.period)
        for time in rhythm.matches {
            let from = time.addingTimeInterval(-lead)
            let until = time.addingTimeInterval(3 * lead)
            guard let first = rows.first, let last = rows.last, first.time <= from, last.time >= until,
                  Recurrence.covered(rows, from: from, until: until) else { continue }
            measured += 1
            let index = stalls.lowerBound(from, by: \.self)
            if index < stalls.count, stalls[index] < until { stalled += 1 }
        }
    }

    var description: String {
        let prefix = "Launches about every \(rhythm.interval)"
        guard measured > 0 else { return prefix + " · No comparable router readings" }
        return prefix + " · Router stalls near \(stalled) of \(measured) measured groups"
    }
}
