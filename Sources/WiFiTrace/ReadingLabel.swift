import SwiftUI

extension RadioReading.Tone {
    var ink: Color {
        switch self {
        case .good: TraceInk.radio
        case .caution: TraceInk.warning
        case .problem: .red
        case .unknown: .secondary
        }
    }
}

/// Keep the explanation next to the value it describes, including while
/// scrubbing a graph or inspecting a saved sample.
struct ReadingLabel: View {
    let kind: TraceKind
    let sample: Sample?

    private var hint: (text: String, help: String, tone: RadioReading.Tone)? {
        let metric: RadioReading.Metric
        switch kind {
        case .noise: metric = .noise
        case .signal: metric = .signal
        case .clarity: metric = .clarity
        case .router:
            guard let sample, sample.usableProbe, let ms = sample.latency else { return nil }
            let help = "Lower is faster. This measures a round trip to your local router."
            if ms >= 200 { return ("Very slow", help, .problem) }
            if ms >= 100 { return ("Slow", help, .caution) }
            if ms >= 50 { return ("Elevated", help, .caution) }
            return ("Quick", help, .good)
        case .transmit, .download, .upload, .topCPU: return nil
        }
        let reading = RadioReading(metric, sample?.radio)
        guard reading.value != nil else { return nil }
        return (reading.label, metric.direction, reading.tone)
    }

    var body: some View {
        if let hint {
            Text(hint.text).font(.caption.weight(.semibold))
                .foregroundStyle(hint.tone.ink).lineLimit(1).help(hint.help)
        }
    }
}

struct CheckSummaryView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connection summary").font(.headline)
            Text("Includes times and readings. App names, network names and addresses are omitted.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(text).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .frame(height: 285).background(.background, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Copy summary") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 430).padding(18)
    }
}
