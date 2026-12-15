import Foundation

/// A split is tied to the frozen interval, including its original outer edges.
/// A reading at the split belongs only to After. The optional settling period
/// removes [split - 10s, split + 10s) without widening either side.
struct RangeComparison: Sendable {
    struct Split: Equatable, Sendable {
        let time: Date
        let canSkip: Bool
        let gap: TimeInterval

        init(_ selection: GraphSelection, at time: Date, skip: Bool = false) {
            let window = selection.window
            self.time = min(window.upperBound, max(window.lowerBound, time))
            canSkip = self.time.timeIntervalSince(window.lowerBound) > 10 &&
                window.upperBound.timeIntervalSince(self.time) > 10
            gap = skip && canSkip ? 10 : 0
        }

        var beforeEnd: Date { time.addingTimeInterval(-gap) }
        var afterStart: Date { time.addingTimeInterval(gap) }
    }

    struct Reading: Identifiable, Sendable {
        let kind: TraceKind
        let before: Double?
        let after: Double?
        let beforeCount: Int
        let afterCount: Int
        var id: TraceKind { kind }

        var change: String {
            guard let before, let after else { return "No comparison" }
            guard min(beforeCount, afterCount) >= 2 else { return "Too few readings" }
            let delta = after - before
            if delta == 0 { return "No change" }
            let higher = delta > 0
            let amount = abs(delta) < 0.1 ? "<0.1" : abs(delta).formatted(.number.precision(.fractionLength(0...1)))
            switch kind {
            case .noise: return amount + (higher ? " dB noisier" : " dB quieter")
            case .signal: return amount + (higher ? " dB stronger" : " dB weaker")
            case .clarity: return amount + (higher ? " dB clearer" : " dB less clear")
            case .router: return amount + (higher ? " ms slower" : " ms faster")
            case .transmit: return amount + (higher ? " Mbps higher" : " Mbps lower")
            case .topCPU: return amount + (higher ? " points higher" : " points lower")
            case .download, .upload:
                let rate = abs(delta) < 1 ? "<1 B/s" : Workload.rate(abs(delta))
                return rate + (higher ? " more" : " less")
            }
        }
    }

    let split: Split
    let before: ChangeComparison.Window
    let after: ChangeComparison.Window
    let readings: [Reading]
    let hasGaps: Bool

    init(_ details: IntervalDetails, split: Split) {
        self.split = split
        let samples = details.evidence.samples
        let left = Array(samples.prefix { $0.time < split.beforeEnd })
        let right = Array(samples.drop { $0.time < split.afterStart })
        let a = ChangeComparison.Window(samples: left, start: details.evidence.start, end: split.beforeEnd)
        let b = ChangeComparison.Window(samples: right, start: split.afterStart, end: details.evidence.end)
        before = a
        after = b
        hasGaps = details.evidence.incomplete || a.incomplete || b.incomplete

        var values = [
            Reading(kind: .noise, before: a.summary.medianNoise, after: b.summary.medianNoise,
                    beforeCount: a.summary.noiseCount, afterCount: b.summary.noiseCount),
            Reading(kind: .signal, before: a.medianSignal, after: b.medianSignal,
                    beforeCount: a.signalCount, afterCount: b.signalCount),
            Reading(kind: .clarity, before: a.medianClarity, after: b.medianClarity,
                    beforeCount: a.clarityCount, afterCount: b.clarityCount),
            Reading(kind: .router, before: a.summary.medianReply, after: b.summary.medianReply,
                    beforeCount: a.summary.replyCount, afterCount: b.summary.replyCount)
        ]
        let kind = details.selection.kind
        if !values.contains(where: { $0.kind == kind }) {
            let x = left.compactMap(kind.value).filter(\.isFinite).sorted()
            let y = right.compactMap(kind.value).filter(\.isFinite).sorted()
            values.append(Reading(kind: kind, before: Summary.percentile(x, fraction: 0.5),
                                  after: Summary.percentile(y, fraction: 0.5),
                                  beforeCount: x.count, afterCount: y.count))
        }
        readings = values
    }
}
