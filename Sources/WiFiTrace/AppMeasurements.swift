import Foundation

/// Keep individual events selectable. Closely timed helpers can share the same
/// readings, so these windows are never counted as independent trials.
struct AppMoment: Hashable, Sendable {
    enum Kind: String, Sendable { case open, start, request }
    let event: ProcessEvent
    let kind: Kind
    var time: Date { event.time }
    var title: String {
        switch kind {
        case .open: "App opened"
        case .start: event.parent == nil ? "Process started" : "\(event.name) started"
        case .request: "\(event.name) requested a scan"
        }
    }

    static func ordered(_ moments: [Self]) -> [Self] {
        Set(moments).sorted {
            if $0.time != $1.time { return $0.time > $1.time }
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            return $0.event.label < $1.event.label
        }
    }
}

struct AppMeasurements {
    enum Metric: String {
        case noise = "Noise", signal = "Signal", clarity = "Clarity"
        var unit: String { self == .clarity ? "dB" : "dBm" }
    }

    struct Side {
        let readings: ChangeComparison.Window
        let peak: Double?

        init(_ samples: [Sample], in range: Range<Date>) {
            readings = ChangeComparison.Window(samples, in: range)
            peak = samples.lazy.filter { range.contains($0.time) && $0.usableProbe && $0.probe == .reply }
                .compactMap(\.latency).max()
        }

        func measurement(_ metric: Metric) -> (median: Double?, count: Int) {
            let observation: (Double?, Int)
            switch metric {
            case .noise: observation = (readings.summary.medianNoise, readings.summary.noiseCount)
            case .signal: observation = (readings.medianSignal, readings.signalCount)
            case .clarity: observation = (readings.medianClarity, readings.clarityCount)
            }
            return (observation.1 >= 2 ? observation.0 : nil, observation.1)
        }
    }

    let before: Side
    let after: Side
    let limitation: String?

    init(_ rows: [Sample], at moment: Date) {
        let start = moment.addingTimeInterval(-7.5)
        let end = moment.addingTimeInterval(7.5)
        let first = rows.lowerBound(start, by: \.time)
        let samples = Array(rows[first...].prefix { $0.time <= end })
        before = Side(samples, in: start..<moment)
        // The chart includes both endpoints. A sample at the event belongs to the second half.
        let exclusiveEnd = Date(timeIntervalSinceReferenceDate: end.timeIntervalSinceReferenceDate.nextUp)
        after = Side(samples, in: moment..<exclusiveEnd)

        guard let link = samples.first?.radio, !before.readings.incomplete, !after.readings.incomplete,
              !zip(samples, samples.dropFirst()).contains(where: { $1.time.timeIntervalSince($0.time) >= 5.5 })
        else {
            limitation = "Incomplete 15 seconds · \(samples.count) readings"
            return
        }
        // An access-point notification can be delivered in the next sample.
        let handoff = rows[first...].prefix { $0.time <= end.addingTimeInterval(6) }.contains {
            $0.activity?.evidence?.handoffs?.contains(where: (start...end).contains) == true
        }
        if handoff || samples.contains(where: {
            $0.radio.state != .connected || $0.radio.channel != link.channel ||
            $0.radio.band != link.band || $0.radio.width != link.width
        }) {
            limitation = "Wi-Fi changed or disconnected during these 15 seconds"
        } else {
            limitation = nil
        }
    }
}
