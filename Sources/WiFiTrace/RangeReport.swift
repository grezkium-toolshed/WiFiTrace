import Foundation

/// Statements about the selected interval, kept separate from the latest reading.
/// Only aggregate measurements go into the shareable text.
struct RangeReport: Sendable {
    struct Finding: Sendable {
        let title: String
        let detail: String
    }

    let checks: Int
    let misses: Int
    let slow: Int
    let median: Double?
    let gaps: Int
    let findings: [Finding]

    init(_ trace: Timeline) {
        let rows = trace.rows
        let replies = rows.filter(\.usableProbe).compactMap(\.latency).sorted()
        let n = replies.count
        median = n == 0 ? nil : (replies[(n - 1) / 2] + replies[n / 2]) / 2
        slow = replies.lazy.filter { $0 >= 200 }.count
        misses = rows.lazy.filter { $0.usableProbe && $0.probe == .timeout }.count
        checks = n + misses
        var gaps = 0, drops = 0, switches = 0, changes = 0
        var weak = 0, strengthCount = 0, unclear = 0, pairedCount = 0
        var consecutive = 0, longest = 0
        var previous: Sample?
        for row in rows {
            if row.elevatedReply {
                consecutive = previous.map { row.continuesProbes(after: $0) } == true ? consecutive + 1 : 1
                longest = max(consecutive, longest)
            } else {
                consecutive = 0
            }
            if let prev = previous {
                if row.time.timeIntervalSince(prev.time) >= 5.5 {
                    gaps += 1
                } else {
                    if prev.radio.state == .connected && [.disconnected, .off].contains(row.radio.state) { drops += 1 }
                    if prev.radio.state == .connected, row.radio.state == .connected,
                       let a = prev.radio.channel, let b = row.radio.channel, a != b { changes += 1 }
                }
            }
            previous = row
            switches += row.activity?.evidence?.handoffs?.filter { $0 >= trace.start && $0 <= trace.end }.count ?? 0
            guard let signal = row.radio.validSignal else { continue }
            strengthCount += 1
            if signal <= -75 { weak += 1 }
            if let clarity = row.radio.clarity {
                pairedCount += 1
                if clarity < 20 { unclear += 1 }
            }
        }
        self.gaps = gaps
        var list = [Finding]()
        if drops > 0 {
            list.append(Finding(title: drops == 1 ? "Wi-Fi disconnected once" : "Wi-Fi disconnected \(drops) times",
                                detail: "Check when Wi-Fi turned off or lost its connection. Sleep gaps are excluded."))
        }
        if misses > 0 || slow > 0 {
            let count = misses + slow
            let detail = checks == misses
                ? "The router may ignore these checks. This alone doesn’t show an internet outage."
                : "\(misses) timed out and \(slow) took 200 ms or longer. Check when they happened."
            let title = checks == 1 ? "One router check was slow or unanswered" :
                "\(count) of \(checks) router checks " + (count == 1 ? "was" : "were") + " slow or unanswered"
            list.append(Finding(title: title, detail: detail))
        }
        if longest >= 3 {
            list.append(Finding(title: "\(longest) replies in a row took at least 100 ms",
                                detail: "Delays like these can interrupt calls. Compare with a quieter time or pause large transfers."))
        }
        let external = trace.external, builtIn = trace.builtIn
        if let a = external.medianNoise, let b = builtIn.medianNoise,
           external.noiseCount >= 15, builtIn.noiseCount >= 15, abs(a - b) >= 8 {
            let direction = a > b ? "higher" : "lower"
            let difference = abs(a - b).formatted(.number.precision(.fractionLength(0...1)))
            list.append(Finding(title: "Noise was \(difference) dB \(direction) with an external display",
                                detail: "This compares typical readings. Location and the connected Wi-Fi point may have changed too."))
        }
        if weak >= 3 {
            list.append(Finding(title: "Weak signal in \(weak) of \(strengthCount) readings",
                                detail: "Only reported signal readings count. Compare the same task closer to the router."))
        }
        if unclear >= 3 {
            list.append(Finding(title: "Low clarity in \(unclear) of \(pairedCount) readings with signal and noise",
                                detail: "The signal was less than 20 dB above the noise. Check for weak signal or nearby interference."))
        }
        if switches > 0 || changes > 0 {
            let title = switches > 0
                ? (switches == 1 ? "One Wi-Fi connection change" : "\(switches) Wi-Fi connection changes")
                : (changes == 1 ? "One channel change" : "\(changes) channel changes")
            let detail = switches > 0
                ? "This Mac may have reconnected or switched access points. A change can happen without a slowdown."
                : "A channel change can be normal. Check whether a delay happened at the same time."
            list.append(Finding(title: title, detail: detail))
        }
        if gaps > 0 {
            list.append(Finding(title: gaps == 1 ? "One gap in the recording" : "\(gaps) gaps in the recording",
                                detail: "The Mac may have slept or recording may have paused. Missing checks don’t count as timeouts."))
        }
        findings = list
    }

    private func routerTitle(last: Sample?) -> String {
        if checks == 0 { return last?.probe == .disabled ? "Router checks were off" : "No router checks" }
        if misses == checks { return "No replies in \(checks) " + (checks == 1 ? "check" : "checks") }
        if misses > 0 { return "\(misses) of \(checks) timed out" }
        return checks == 1 ? "One check answered" : "All \(checks) checks answered"
    }

    func text(for trace: Timeline) -> String {
        let check = ConnectionCheck(trace.rows, live: false)
        let time = DateFormatter()
        time.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        var lines = ["WiFiTrace · Local Wi-Fi check"]
        if let start = trace.rows.first?.time, let end = trace.rows.last?.time {
            lines.append(time.string(from: start) + " – " + time.string(from: end))
        }
        lines.append("")
        lines.append("Last reading · " + check.title)
        lines.append(check.advice)
        for reading in check.readings {
            lines.append(reading.metric.rawValue + " · " + reading.label + (reading.value == nil ? "" : " (\(reading.number))"))
        }
        lines.append("")
        let measurements = trace.rows.count
        lines.append("Selected interval · " + (measurements == 1 ? "1 reading" : "\(measurements) readings"))
        lines.append("Router · " + routerTitle(last: trace.rows.last))
        if let median { lines.append("Typical reply · \(Sample.ms(median)) ms") }
        for item in findings {
            lines.append("• " + item.title + ". " + item.detail)
        }
        lines.append("Router checks cover the local path. No internet speed or call quality test was run.")
        return lines.joined(separator: "\n")
    }
}
