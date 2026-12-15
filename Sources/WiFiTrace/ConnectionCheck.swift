import Foundation

/// A radio reading describes a single moment. Never combine signal and noise
/// from different samples, even if they are only two seconds apart.
struct RadioReading: Equatable, Sendable {
    enum Metric: String, CaseIterable, Identifiable, Sendable {
        case signal = "Signal strength"
        case noise = "Background noise"
        case clarity = "Signal clarity"
        var id: Self { self }

        var symbol: String {
            switch self {
            case .signal: "wifi"
            case .noise: "waveform"
            case .clarity: "antenna.radiowaves.left.and.right"
            }
        }

        var direction: String {
            switch self {
            case .signal: "Higher is stronger"
            case .noise: "Lower is quieter"
            case .clarity: "Higher is clearer"
            }
        }

        var explanation: String {
            switch self {
            case .signal: "Higher is stronger. −55 dBm is closer to zero and stronger than −75 dBm."
            case .noise: "Lower is quieter. −95 dBm is more negative and quieter than −75 dBm."
            case .clarity: "Higher is clearer. Signal minus noise gives the signal-to-noise ratio (SNR) in dB. Aim for 25 dB or more for calls."
            }
        }

        // Use the same guides for individual samples and fractional medians.
        func grade(_ value: Double) -> (label: String, tone: Tone) {
            switch self {
            case .signal:
                if value >= -67 { return ("Strong", .good) }
                if value > -75 { return ("Fair", .caution) }
                return ("Weak", .problem)
            case .noise:
                if value <= -90 { return ("Quiet", .good) }
                if value < -80 { return ("Moderate", .caution) }
                return ("High", .problem)
            case .clarity:
                if value >= 25 { return ("Clear", .good) }
                if value >= 20 { return ("Fair", .caution) }
                return ("Low", .problem)
            }
        }
    }

    enum Tone: Sendable { case good, caution, problem, unknown }

    let metric: Metric
    let value: Int?
    let label: String
    let tone: Tone

    var number: String {
        guard let value else { return "—" }
        return "\(value < 0 ? "−" : "")\(abs(value)) " + (metric == .clarity ? "dB" : "dBm")
    }

    init(_ metric: Metric, _ radio: Radio?) {
        self.metric = metric
        switch metric {
        case .signal: value = radio?.validSignal
        case .noise: value = radio?.validNoise
        case .clarity: value = radio?.clarity
        }
        guard let value else {
            label = "Unavailable"
            tone = .unknown
            return
        }
        (label, tone) = metric.grade(Double(value))
    }
}

/// A short assessment of the last recorded point and up to one minute of
/// contiguous local replies. Older incidents belong to the separate range view.
struct ConnectionCheck: Sendable {
    enum State: Sendable {
        case waiting, unavailable, off, disconnected, weak, noisy, lowClarity
        case noReplies, delay, highDelay, fair, checksOff, noRoute, limited, good
    }

    let state: State
    let title: String
    let short: String
    let advice: String
    let tone: RadioReading.Tone
    let signal: RadioReading
    let noise: RadioReading
    let clarity: RadioReading
    var readings: [RadioReading] { [signal, noise, clarity] }

    init(_ rows: [Sample], live: Bool = true) {
        let radio = rows.last?.radio
        signal = RadioReading(.signal, radio)
        noise = RadioReading(.noise, radio)
        clarity = RadioReading(.clarity, radio)
        let answer = Self.assessment(rows, live: live, signal: signal, noise: noise, clarity: clarity)
        (state, title, short, advice, tone) = answer
    }

    private typealias Answer = (State, String, String, String, RadioReading.Tone)

    private static func assessment(_ rows: [Sample], live: Bool, signal: RadioReading, noise: RadioReading,
                                   clarity: RadioReading) -> Answer {
        guard let last = rows.last else {
            if !live {
                return (.waiting, "No readings in this range", "No data", "Try another time range. No connection assessment is available here.", .unknown)
            }
            return (.waiting, "Waiting for a reading", "Waiting", "Readings appear about every two seconds while your Mac is awake.", .unknown)
        }
        switch last.radio.state {
        case .off:
            return (.off, "Wi-Fi is off", "Off", "Turn on Wi-Fi in Control Center to check this connection.", .unknown)
        case .disconnected:
            return (.disconnected, "Wi-Fi isn’t connected", "Offline", "Choose a Wi-Fi network in Control Center. Other connections may still work.", .problem)
        case .unavailable:
            return (.unavailable, "Wi-Fi readings unavailable", "No data", "macOS hasn’t reported a Wi-Fi interface. Check that Wi-Fi is available on this Mac.", .unknown)
        case .connected: break
        }

        let recent = recentProbes(rows)
        let timeouts = recent.lazy.filter { $0.probe == .timeout }.count
        let slow = recent.lazy.filter { ($0.latency ?? 0) >= 200 }.count
        if signal.tone == .problem {
            return (.weak, "The Wi-Fi signal is weak", "Weak", "Move closer to the router or mesh point. Watch whether signal strength and router replies improve together.", .problem)
        }
        if clarity.tone == .problem {
            if noise.tone == .problem {
                return (.noisy, "Noise is competing with your signal", "Noisy", "Try moving nearby cables or accessories away from the Mac, one at a time. Watch whether clarity improves.", .problem)
            }
            return (.lowClarity, "The signal barely stands out", "Low clarity", "Background noise is close to the signal level. Move nearer the router and check the gap again.", .problem)
        }
        if recent.count >= 3 && timeouts == recent.count {
            return (.noReplies, "The router hasn’t answered", "No replies", "Some routers ignore these checks. Try opening a website before assuming the connection is down.", .caution)
        }
        if timeouts > 0 || slow > 0 {
            let recentProblem = last.slowProbe
            let title = recentProblem ? "A router check was delayed" : "Recent router delays"
            let detail = timeouts > 0
                ? "\(timeouts) of \(recent.count) recent checks timed out."
                : "\(slow) of \(recent.count) recent replies took at least 200 ms."
            return (.delay, title, "Delay", detail + " Check the router graph for spikes or Timings for a repeating pattern.",
                    timeouts >= 2 ? .problem : .caution)
        }
        if recent.count >= 3, recent.suffix(3).allSatisfy(\.elevatedReply) {
            return (.highDelay, "The router is responding slowly", "Slow", "Three replies in a row took at least 100 ms. Pause a large transfer or move closer and compare again.", .caution)
        }
        if noise.tone == .problem && clarity.tone != .good {
            return (.noisy, "Background noise is high", "Noisy", "Try changing the position of one nearby device or cable. Noise alone can’t identify the source.", .caution)
        }
        if signal.tone == .caution || clarity.tone == .caution {
            return (.fair, "Wi-Fi could be clearer", "Fair", "Calls may be sensitive to small changes. Try a spot closer to the router or away from nearby electronics.", .caution)
        }
        if last.probe == .disabled {
            if !live {
                return (.checksOff, "Router checks were off", "Radio only", "Only the Wi-Fi readings are available at this point.", .unknown)
            }
            return (.checksOff, "Router checks are off", "Radio only", "You can still see Wi-Fi readings. Turn on “Measure router delay” in settings to check the local connection.", .unknown)
        }
        if !last.usableProbe {
            return (.noRoute, "Router checks unavailable", "No check", "Wi-Fi may not be the main connection. Check Ethernet, VPN routing or Local Network access in System Settings.", .unknown)
        }
        if recent.count < 3 {
            if !live {
                return (.waiting, "Too few recorded checks", "Limited", "The last stretch has fewer than three consecutive router checks on the same connection.", .unknown)
            }
            return (.waiting, "Checking the connection", "Checking", "Collecting a few router replies before assessing the local connection.", .unknown)
        }
        if signal.value == nil || noise.value == nil {
            return (.limited, "The router is responding", "Replies OK", "macOS hasn’t provided both signal and noise. WiFiTrace can still check for delays to your router.", .unknown)
        }
        return (.good, live ? "Local Wi-Fi looks good now" : "Local Wi-Fi looked good",
                "Good", "The signal was clear and recent router checks succeeded. If an app is slow, compare it with another app or device.", .good)
    }

    private static func recentProbes(_ rows: [Sample]) -> ArraySlice<Sample> {
        guard let last = rows.last, last.usableProbe else { return [] }
        var first = rows.count - 1
        while first > 0 {
            let prev = rows[first - 1], current = rows[first]
            guard current.continuesProbes(after: prev), last.time.timeIntervalSince(prev.time) <= 60 else { break }
            first -= 1
        }
        return rows[first...]
    }
}
