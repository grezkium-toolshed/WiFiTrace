import Foundation

struct ChangeComparison: Sendable {
    struct Anchor: Identifiable, Sendable {
        let id: Date
        let label: String
    }

    struct Window: Sendable {
        let summary: Summary
        let signalCount: Int
        let medianSignal: Double?
        let clarityCount: Int
        let medianClarity: Double?
        let incomplete: Bool

        init(_ rows: [Sample], in range: Range<Date>) {
            let samples = rows.filter { range.contains($0.time) }
            summary = Summary(samples)
            let signals = samples.compactMap(\.radio.validSignal)
            let clarity = samples.compactMap(\.radio.clarity)
            signalCount = signals.count
            medianSignal = Self.median(signals)
            clarityCount = clarity.count
            medianClarity = Self.median(clarity)
            // Allow normal two-second sampling jitter at either edge.
            incomplete = samples.isEmpty ||
                (samples.first?.time ?? .distantFuture).timeIntervalSince(range.lowerBound) > 3.5 ||
                range.upperBound.timeIntervalSince(samples.last?.time ?? .distantPast) > 3.5 ||
                zip(samples, samples.dropFirst()).contains { $1.time.timeIntervalSince($0.time) >= 5.5 }
        }

        private static func median(_ values: [Int]) -> Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted(), n = values.count
            return Double(sorted[(n - 1) / 2] + sorted[n / 2]) / 2
        }
    }

    let anchors: [Anchor]
    let time: Date
    let before: Window
    let after: Window
    let end: Date
    let endedEarly: Bool
    let wifiChanged: Bool
    let anotherChange: Bool

    init?(_ rows: [Sample], selected: Date?, minutes: Int) {
        var choices = [Anchor]()
        for i in rows.indices.reversed() {
            let sample = rows[i]
            if sample.marked {
                choices.append(Anchor(id: sample.time, label: "Marker"))
            } else if i > 0, sample.displays != rows[i - 1].displays,
                      let screen = sample.changes(after: rows[i - 1]).first(where: { $0.kind == .screen }) {
                choices.append(Anchor(id: sample.time, label: "Display · " + screen.name))
            }
        }
        guard let anchor = choices.first(where: { $0.id == selected }) ?? choices.first else { return nil }
        anchors = choices
        time = anchor.id
        let duration = Double(minutes * 60)
        let left = anchor.id.addingTimeInterval(-10)
        let right = anchor.id.addingTimeInterval(10)
        let start = left.addingTimeInterval(-duration)
        let finish = right.addingTimeInterval(duration)
        let range = start..<finish
        let span = rows.filter { range.contains($0.time) }
        before = Window(span, in: start..<left)
        after = Window(span, in: right..<finish)
        end = finish
        endedEarly = (rows.last?.time ?? .distantPast) < finish

        // Look through the skipped transition too. A reconnect during a swap matters.
        let first = span.first?.radio
        wifiChanged = span.contains { sample in
            let radio = sample.radio
            return radio.state != first?.state || radio.channel != first?.channel ||
                radio.band != first?.band || radio.width != first?.width ||
                sample.activity?.evidence?.handoffs?.contains(where: range.contains) == true
        }
        anotherChange = choices.contains { $0.id != anchor.id && range.contains($0.id) }
    }
}
