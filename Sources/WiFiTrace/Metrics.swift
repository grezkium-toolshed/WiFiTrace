import SwiftUI

enum LiveModule: String, CaseIterable, Identifiable {
    case overview = "Overview", radio = "Wi-Fi", traffic = "Traffic", all = "All graphs"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "waveform.path.ecg"
        case .radio: "wifi"
        case .traffic: "arrow.up.arrow.down"
        case .all: "chart.xyaxis.line"
        }
    }
}

enum MenuMetric: String, CaseIterable, Identifiable {
    case noise = "Wi-Fi noise"
    case status = "Connection status"
    case delay = "Router delay"
    case pair = "Noise and delay"
    case graph = "Router history"
    case traffic = "Download and upload"
    case icon = "Icon only"
    var id: String { rawValue }
}

enum TraceKind: CaseIterable {
    case noise, router, signal, clarity, transmit, download, upload, topCPU

    var title: String {
        switch self {
        case .noise: "Wi-Fi noise"
        case .router: "Router delay"
        case .signal: "Signal strength"
        case .clarity: "Signal clarity (SNR)"
        case .transmit: "Wi-Fi link rate"
        case .download: "Download"
        case .upload: "Upload"
        case .topCPU: "Top process CPU"
        }
    }

    var symbol: String {
        switch self {
        case .noise: "waveform"
        case .router: "point.3.connected.trianglepath.dotted"
        case .signal: "wifi"
        case .clarity: "waveform.path"
        case .transmit: "antenna.radiowaves.left.and.right"
        case .download: "arrow.down.circle.fill"
        case .upload: "arrow.up.circle.fill"
        case .topCPU: "cpu"
        }
    }

    var color: Color {
        switch self {
        case .noise, .upload: TraceInk.radio
        case .router, .download: TraceInk.delay
        case .transmit: .purple
        case .signal: .indigo
        case .clarity: TraceInk.radio
        case .topCPU: .orange
        }
    }

    var radioLevel: Bool { self == .noise || self == .signal || self == .clarity }
    var traffic: Bool { self == .download || self == .upload }

    var radioMetric: RadioReading.Metric? {
        switch self {
        case .noise: .noise
        case .signal: .signal
        case .clarity: .clarity
        default: nil
        }
    }

    var explanation: String {
        if let radioMetric { return radioMetric.explanation }
        return self == .router ? "Lower is faster. This measures a round trip to your local router." : ""
    }

    func grade(_ value: Double?) -> (label: String, tone: RadioReading.Tone)? {
        guard let value, value.isFinite else { return nil }
        if let radioMetric {
            guard self == .clarity || (-127.0..<0).contains(value) else { return nil }
            return radioMetric.grade(value)
        }
        guard self == .router, value >= 0 else { return nil }
        if value >= 200 { return ("Very slow", .problem) }
        if value >= 100 { return ("Slow", .caution) }
        if value >= 50 { return ("Elevated", .caution) }
        return ("Quick", .good)
    }

    func grade(for sample: Sample?) -> (label: String, tone: RadioReading.Tone)? {
        guard let sample else { return nil }
        if self == .router && sample.usableProbe && sample.probe == .timeout {
            return ("Timeout", .problem)
        }
        return grade(value(sample))
    }

    func value(_ sample: Sample) -> Double? {
        switch self {
        case .noise: sample.radio.validNoise.map(Double.init)
        case .router: sample.usableProbe ? sample.latency : nil
        case .signal: sample.radio.validSignal.map(Double.init)
        case .clarity: sample.radio.clarity.map(Double.init)
        case .transmit: sample.radio.txMbps
        case .download: sample.receivedPerSecond
        case .upload: sample.sentPerSecond
        case .topCPU: sample.activity?.workload?.cpuPercent
        }
    }

    func reading(_ sample: Sample?) -> (number: String, unit: String) {
        let v = sample.flatMap(value)
        switch self {
        case .signal, .noise, .clarity:
            return (v.map { $0 < 0 ? "−\(Int(-$0))" : String(Int($0)) } ?? "—", self == .clarity ? "dB" : "dBm")
        case .router:
            if let sample, sample.probe != .reply { return (sample.delayDescription, "") }
            return (v.map { Sample.ms($0) } ?? "—", "ms")
        case .transmit: return (v.map { String(Int($0.rounded())) } ?? "—", "Mbps")
        case .topCPU: return (v.map { String(Int($0.rounded())) } ?? "—", "%")
        case .download, .upload:
            let label = Workload.rate(v).split(separator: " ", maxSplits: 1)
            return (label.first.map(String.init) ?? "—", label.count == 2 ? String(label[1]) : "")
        }
    }

    func range(_ rows: [Sample]) -> (low: Double, high: Double) {
        let values = rows.compactMap(value)
        let peak = values.max() ?? 0
        if self == .clarity {
            return (min(0, floor((values.min() ?? 0) / 10) * 10), max(50, ceil(peak / 10) * 10))
        }
        if radioLevel {
            let low = min(-100, floor((values.min() ?? -100) / 10) * 10)
            let high = max(self == .signal ? -30.0 : -60.0, ceil((values.max() ?? -60) / 10) * 10)
            return (low, high)
        }
        if self == .router {
            return (0, peak <= 50 ? 50 : peak <= 100 ? 100 : peak <= 250 ? 250 : peak <= 500 ? 500 : 1200)
        }
        if self == .topCPU { return (0, max(100, ceil(peak / 100) * 100)) }
        let base = pow(10.0, floor(log10(max(peak, traffic ? 1000 : 10))))
        let steps = [1.0, 2, 4, 6, 8, 10]
        let top = steps.first { $0 * base >= peak } ?? 10
        return (0, top * base)
    }

    func tick(_ value: Double) -> String {
        guard traffic, value >= 1_000 else { return String(Int(value)) }
        let divisor = value >= 1e9 ? 1e9 : value >= 1e6 ? 1e6 : 1e3
        return (value / divisor).formatted(.number.precision(.fractionLength(0...1))) +
            (divisor == 1e9 ? "G" : divisor == 1e6 ? "M" : "k")
    }

    var unavailable: String {
        switch self {
        case .signal: "Signal strength unavailable from macOS"
        case .clarity: "Clarity needs signal and noise at the same time"
        case .noise: "No noise readings from macOS"
        case .router: "No active Wi-Fi gateway"
        case .transmit: "No link rate reported"
        case .download, .upload: "No Wi-Fi traffic measurements"
        case .topCPU: "No process readings"
        }
    }
}

/// Each column covers equal time and preserves its worst observed probe.
/// A gap stays unclassified even when the neighboring readings succeeded.
struct ReplyHistory: View {
    let rows: [Sample]
    let start: Date
    let end: Date
    let count: Int

    enum State: Int {
        case unknown, normal, elevated, slow, timeout
        var color: Color {
            switch self {
            case .unknown: Color.secondary.opacity(0.15)
            case .normal: TraceInk.good
            case .elevated: TraceInk.review
            case .slow, .timeout: TraceInk.poor
            }
        }
        var fraction: CGFloat {
            switch self {
            case .unknown: 0.18
            case .normal: 0.39
            case .elevated: 0.6
            case .slow: 0.80
            case .timeout: 1
            }
        }
    }

    var columns: [State] {
        let duration = end.timeIntervalSince(start)
        guard duration > 0, count > 0 else { return [] }
        var result = [State](repeating: .unknown, count: count)
        for row in rows where row.time >= start && row.time <= end && row.usableProbe {
            let i = min(count - 1, Int(row.time.timeIntervalSince(start) / duration * Double(count)))
            let state: State
            switch TraceKind.router.grade(for: row)?.tone {
            case .good: state = .normal
            case .caution: state = .elevated
            case .problem: state = row.probe == .timeout ? .timeout : .slow
            default: state = .unknown
            }
            if state.rawValue > result[i].rawValue { result[i] = state }
        }
        return result
    }

    var body: some View {
        let cells = columns
        Canvas { context, size in
            let stride = size.width / CGFloat(max(cells.count, 1))
            for (i, state) in cells.enumerated() {
                let height = max(1, size.height * state.fraction)
                let rect = CGRect(x: CGFloat(i) * stride, y: size.height - height,
                                  width: max(1, stride - 1.7), height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(state.color))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Router reply history")
        .accessibilityValue("\(cells.filter { $0 == .elevated }.count) elevated intervals, \(cells.filter { $0 == .slow }.count) very slow, \(cells.filter { $0 == .timeout }.count) with timeouts, \(cells.filter { $0 == .unknown }.count) without measurements")
        .help("Each bar shows the worst check in five seconds. Green is under 50 ms, yellow is 50 to under 200 ms and red is 200 ms or slower. The tallest bars are timeouts. Gray means no reading.")
    }
}
