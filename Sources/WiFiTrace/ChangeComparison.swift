import Foundation

struct ChangeComparison: Sendable {
    struct Anchor: Identifiable, Sendable {
        let id: Date
        let changes: [String]

        var label: String {
            let first = changes.first ?? "Change"
            return changes.count > 1 ? "\(first)  +\(changes.count - 1)" : first
        }
    }

    struct Window: Sendable {
        let summary: Summary
        let signalCount: Int
        let medianSignal: Double?
        let clarityCount: Int
        let medianClarity: Double?
        let slowReplies: Int
        let incomplete: Bool

        init(_ rows: [Sample], in range: Range<Date>) {
            self.init(samples: rows.filter { range.contains($0.time) }, start: range.lowerBound, end: range.upperBound)
        }

        init(samples: [Sample], start: Date, end: Date) {
            summary = Summary(samples)
            slowReplies = samples.count(where: \.elevatedReply)
            let signals = samples.compactMap(\.radio.validSignal)
            let clarity = samples.compactMap(\.radio.clarity)
            signalCount = signals.count
            medianSignal = Self.median(signals)
            clarityCount = clarity.count
            medianClarity = Self.median(clarity)
            // Allow normal two-second sampling jitter at either edge.
            incomplete = samples.isEmpty ||
                (samples.first?.time ?? .distantFuture).timeIntervalSince(start) > 3.5 ||
                end.timeIntervalSince(samples.last?.time ?? .distantPast) > 3.5 ||
                zip(samples, samples.dropFirst()).contains { $1.time.timeIntervalSince($0.time) >= 5.5 }
        }

        private static func median(_ values: [Int]) -> Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted(), n = values.count
            return Double(sorted[(n - 1) / 2] + sorted[n / 2]) / 2
        }
    }

    let anchors: [Anchor]
    let anchor: Anchor
    var time: Date { anchor.id }
    let before: Window
    let after: Window
    let end: Date
    let endedEarly: Bool
    let wifiChanged: Bool
    let anotherChange: Bool

    init?(_ rows: [Sample], selected: Date?, minutes: Int) {
        // A dock can report several changes at the same instant. They share
        // one pair of windows, but every observed change remains visible.
        var groups = [Date: [String]]()
        for (i, sample) in rows.enumerated() {
            let previous = i == 0 ? nil : rows[i - 1]
            guard sample.marked || sample.displays != previous?.displays ||
                    sample.activity?.events.contains(where: \.isPeripheral) == true else { continue }
            for event in sample.changes(after: previous) where event.isPeripheral || event.kind == .marker {
                switch event.kind {
                case .marker: groups[event.time, default: []].insert(event.description, at: 0)
                case .screen: groups[event.time, default: []].insert("Display · " + event.name, at: 0)
                default: groups[event.time, default: []].append(event.description)
                }
            }
        }
        let choices = groups.map { Anchor(id: $0.key, changes: $0.value) }.sorted { $0.id > $1.id }
        // An expired selection must never silently open a different event.
        guard let target = selected ?? choices.first?.id,
              let anchor = choices.first(where: { $0.id == target }) else { return nil }
        anchors = choices
        self.anchor = anchor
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
        wifiChanged = Self.linkVaried(in: span) || rows.contains {
            // A handoff near a boundary may arrive in the next sample.
            $0.activity?.evidence?.handoffs?.contains(where: range.contains) == true
        }
        anotherChange = choices.contains { $0.id != anchor.id && range.contains($0.id) }
    }

    // Different readings on either side of a gap are a reason for caution,
    // even when we cannot place a transition at any particular instant.
    static func linkVaried(in rows: [Sample]) -> Bool {
        guard let first = rows.first?.radio else { return false }
        return rows.dropFirst().contains { sample in
            let radio = sample.radio
            return radio.state != first.state || radio.channel != first.channel ||
                radio.band != first.band || radio.width != first.width
        }
    }
}
