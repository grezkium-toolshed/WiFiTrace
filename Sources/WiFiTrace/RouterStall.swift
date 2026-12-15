import Foundation

/// A slow interval on a single Wi-Fi link. Keep the first unanswered probe
/// separately so a mildly slow lead-in does not move a repeating timeout.
struct RouterStall: Sendable {
    let first: Int
    let last: Int
    let timeout: Date?
    let missing: Int
    let peak: Double

    static func find(in rows: [Sample]) -> [RouterStall] {
        var result = [RouterStall]()
        var i = 0
        while i < rows.count {
            let row = rows[i]
            guard row.usableProbe && row.slowProbe else { i += 1; continue }
            var j = i, count = 1, missing = row.probe == .timeout ? 1 : 0
            var firstTimeout = missing == 1 ? row.time : nil
            var peak = row.latency ?? 0
            var k = i + 1
            while k < rows.count, rows[k].time.timeIntervalSince(rows[j].time) < 5.5 {
                // A fast reply can separate two slow measurements on one link.
                guard rows[k].continuesProbes(after: rows[k - 1]) else { break }
                if rows[k].slowProbe {
                    j = k
                    count += 1
                    peak = max(peak, rows[k].latency ?? 0)
                    if rows[k].probe == .timeout {
                        missing += 1
                        if firstTimeout == nil { firstTimeout = rows[k].time }
                    }
                }
                k += 1
            }
            if count >= 2 || missing > 0 || peak >= 500 {
                result.append(Self(first: i, last: j, timeout: firstTimeout, missing: missing, peak: peak))
            }
            i = j + 1
        }
        return result
    }
}

extension Sample {
    var usableProbe: Bool { radio.state == .connected && (probe == .reply || probe == .timeout) }
    var slowProbe: Bool { probe == .timeout || (latency ?? 0) >= 200 }
    var elevatedReply: Bool { usableProbe && probe == .reply && (latency ?? 0) >= 100 }

    func continuesProbes(after previous: Sample) -> Bool {
        let gap = time.timeIntervalSince(previous.time)
        return previous.usableProbe && usableProbe && gap > 0 && gap < 5.5 &&
            previous.radio.band == radio.band && previous.radio.channel == radio.channel &&
            activity?.evidence?.handoffs?.isEmpty != false
    }
}

extension Array {
    /// Index of the first observation at or after a timestamp in a sorted array.
    func lowerBound(_ date: Date, by key: KeyPath<Element, Date>) -> Int {
        var lo = 0, hi = count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if self[mid][keyPath: key] < date { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
