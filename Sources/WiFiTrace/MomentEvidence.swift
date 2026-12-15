import Foundation

/// A local inspection of an interval in an ordered recording. Events can arrive
/// after their timestamp, so their capture row does not define membership.
struct MomentEvidence: Sendable {
    struct Event: Sendable, Identifiable {
        let id: Int
        let time: Date
        let title: String
        let symbol: String
        let app: String?
        let isPeripheral: Bool
        let kind: ActivityEvent.Kind?
    }

    let center: Date
    let start: Date
    let end: Date
    let samples: [Sample]
    let events: [Event]
    /// Sampling coverage only. Individual probes and named activity are optional.
    let incomplete: Bool

    static let deliveryDelay: TimeInterval = 90

    static func window(around center: Date) -> ClosedRange<Date> {
        center.addingTimeInterval(-7.5)...center.addingTimeInterval(7.5)
    }

    init(rows: [Sample], center: Date) {
        self.init(rows: rows, window: Self.window(around: center))
    }

    init(rows: [Sample], window: ClosedRange<Date>) {
        start = window.lowerBound
        end = window.upperBound
        center = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
        let first = rows.lowerBound(start, by: \.time)
        let readings = rows[first...].prefix { $0.time <= window.upperBound }
        samples = Array(readings)
        if let left = readings.first, let right = readings.last {
            incomplete = left.time.timeIntervalSince(start) > 3.5 || end.timeIntervalSince(right.time) > 3.5 ||
                zip(readings, readings.dropFirst()).contains { $1.time.timeIntervalSince($0.time) >= 5.5 }
        } else {
            incomplete = true
        }

        var observed = [Event]()
        func add(_ time: Date, _ title: String, _ symbol: String, app: String? = nil,
                 change: ActivityEvent? = nil) {
            guard window.contains(time) else { return }
            observed.append(Event(id: observed.count, time: time, title: title, symbol: symbol,
                                  app: app, isPeripheral: change?.isPeripheral ?? false, kind: change?.kind))
        }

        // RequestMatcher admits requests up to 90 seconds old. ScanAudit saves
        // its pending batch on the next sample, even if that sample is late.
        let deadline = end.addingTimeInterval(Self.deliveryDelay)
        for i in first..<rows.count {
            let row = rows[i]
            let evidence = row.activity?.evidence
            let previous = i > 0 && row.time <= end ? rows[i - 1] : nil
            for change in row.changes(after: previous) where window.contains(change.time) {
                var app: String?
                var title = change.description
                switch change.kind {
                case .launch, .exit:
                    app = change.name
                case .scanRequest:
                    let request = evidence?.requests?.first { $0.time == change.time && $0.label == change.name }
                    app = request?.parent ?? request?.name ?? change.name
                case .screen:
                    title = "Display · " + change.name
                case .channel:
                    if title.isEmpty { title = "Wi-Fi connected" }
                default: break
                }
                add(change.time, title, change.symbol, app: app, change: change)
            }
            for process in evidence?.starts ?? [] where window.contains(process.time) {
                add(process.time, "\(process.label) started", "app.dashed", app: process.parent ?? process.name)
            }
            if row.time > deadline { break }
            if let previous, row.time.timeIntervalSince(previous.time) < 5.5,
               let old = previous.radio.validNoise, let new = row.radio.validNoise, abs(new - old) >= 8 {
                let delta = abs(new - old)
                add(row.time, "Noise \(old) → \(new) dBm · \(delta) dB " + (new > old ? "noisier" : "quieter"), "waveform")
            }
            guard row.time <= end, row.usableProbe else { continue }
            if row.probe == .timeout {
                add(row.time, "Router timeout", "clock.badge.exclamationmark")
            } else if row.elevatedReply {
                add(row.time, "Router reply · " + row.delayDescription, "clock")
            }
        }
        events = observed.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
    }
}
