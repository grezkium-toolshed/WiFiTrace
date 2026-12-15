import Foundation

/// Only short labels and times enter the rolling history. Process IDs never do.
struct ProcessEvent: Codable, Equatable, Hashable, Sendable {
    let time: Date
    let name: String
    let parent: String?

    init(time: Date, name: String, parent: String? = nil) {
        self.time = time
        self.name = Self.basename(name)
        self.parent = parent.map(Self.basename)
    }

    private static func basename(_ text: String) -> String {
        ActivityEvent.label(text.split(separator: "/").last.map(String.init) ?? "Unknown")
    }

    var label: String {
        if let parent, parent != name { return "\(parent) → \(name)" }
        return name
    }
}

struct ProcessEvidence: Codable, Equatable, Sendable {
    // nil means no observation. An empty array means the source was available.
    var starts: [ProcessEvent]?
    var updates: [Date]?
    var handoffs: [Date]?
    var requests: [ProcessEvent]?
}

/// A short join window covers requests from workers that have exited by the
/// time the system writes its log. Match the launch time as well as PID and name.
struct RequestMatcher {
    private var launches: [ProcessStart] = []
    private var seen = Set<ProcessEvent>()

    mutating func record(_ starts: [ProcessStart], now: Date) {
        launches.append(contentsOf: starts)
        if launches.count > 4096 { launches.removeFirst(launches.count - 4096) }
        launches.removeAll { now.timeIntervalSince($0.time) > 105 }
    }

    mutating func resolve(_ requests: [ScanRequest], since enabled: Date, now: Date) -> [ProcessEvent] {
        seen = seen.filter { now.timeIntervalSince($0.time) <= 90 }
        var result = [ProcessEvent]()
        for request in requests where request.time >= enabled && (0...90).contains(now.timeIntervalSince(request.time)) {
            let start = launches.last { $0.pid == request.pid && $0.time <= request.time }
            let parent: String?
            if let start, start.name == request.name, request.time.timeIntervalSince(start.time) <= 15 {
                parent = start.parent
            } else {
                parent = nil
            }
            let event = ProcessEvent(time: request.time, name: request.name, parent: parent)
            // A second overlapping query must not add another request for a
            // worker whose original launch has since left the ring.
            let key = ProcessEvent(time: request.time, name: request.name)
            if seen.insert(key).inserted { result.append(event) }
        }
        return result
    }
}
