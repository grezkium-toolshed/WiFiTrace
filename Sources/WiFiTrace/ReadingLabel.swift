import SwiftUI

extension RadioReading.Tone {
    // A deeper yellow keeps thin chart strokes visible on a light background.
    var ink: Color {
        switch self {
        case .good: TraceInk.good
        case .caution: TraceInk.review
        case .problem: TraceInk.poor
        case .unknown: .secondary
        }
    }

    var description: String {
        switch self {
        case .good: "Good"
        case .caution: "Review"
        case .problem: "Poor"
        case .unknown: "Unavailable"
        }
    }

    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .problem: "xmark.circle.fill"
        case .unknown: "minus.circle"
        }
    }
}

/// Shape, color and text carry the same meaning in light and dark mode.
struct ReadingMark: View {
    let tone: RadioReading.Tone
    var body: some View {
        Image(systemName: tone.symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(tone == .caution ? Color.black : Color.white,
                             tone == .caution ? Color.yellow : tone.ink)
            .font(.system(size: 12, weight: .semibold))
            .accessibilityLabel(tone.description)
    }
}

struct ReadingKey: View {
    @State private var showRanges = false

    var body: some View {
        Button { showRanges.toggle() } label: {
            HStack(spacing: 11) {
                ForEach([RadioReading.Tone.good, .caution, .problem], id: \.self) { tone in
                    HStack(spacing: 4) {
                        ReadingMark(tone: tone).accessibilityHidden(true)
                        Text(tone.description)
                    }
                }
                Image(systemName: "info.circle").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).font(.caption.weight(.medium)).fixedSize()
        .help("See how to read the colors and numbers")
        .accessibilityLabel("Good, review and poor. Show reading ranges")
        .popover(isPresented: $showRanges) { ReadingRanges() }
    }
}

struct ReadingRanges: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reading the colors").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 17, verticalSpacing: 9) {
                GridRow {
                    Text("Reading")
                    heading(.good)
                    heading(.caution)
                    heading(.problem)
                }.fontWeight(.semibold)
                Divider()
                range("Noise (dBm)", "−90 or less", "−89 to −81", "−80 or more")
                range("Signal (dBm)", "−67 or more", "−74 to −68", "−75 or less")
                range("Clarity (dB)", "25 or more", "20 to 24", "Below 20")
                range("Router (ms)", "Below 50", "50 to <200", "200+ or timeout")
            }.monospacedDigit()
            Divider()
            Text("Noise and signal use dBm. For noise, −95 dBm is quieter than −75 dBm. For signal, −55 dBm is stronger than −75 dBm.")
            Text("Clarity is the gap between signal and noise, also called SNR. With −60 dBm signal and −90 dBm noise, the gap is 30 dB. Higher is better.")
            Text("These guides rate individual readings. A dash means no data. The dashed noise line is a separate guide you can adjust.")
                .foregroundStyle(.secondary)
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .padding(18).frame(width: 455)
    }

    private func heading(_ tone: RadioReading.Tone) -> some View {
        HStack(spacing: 4) {
            ReadingMark(tone: tone).accessibilityHidden(true)
            Text(tone.description)
        }
    }

    private func range(_ name: String, _ good: String, _ review: String, _ poor: String) -> some View {
        GridRow {
            Text(name)
            Text(good)
            Text(review)
            Text(poor)
        }
    }
}

struct ReadingLabel: View {
    let kind: TraceKind
    let sample: Sample?

    var body: some View {
        if let grade = kind.grade(for: sample) {
            HStack(spacing: 4) {
                ReadingMark(tone: grade.tone)
                if kind != .router || sample?.probe != .timeout {
                    Text(grade.label).font(.caption.weight(.semibold))
                        .foregroundStyle(.primary).lineLimit(1)
                }
            }
            .help(kind.explanation)
            .accessibilityElement(children: .combine)
            .accessibilityHint(kind.explanation)
        }
    }
}

struct GradedValue: View {
    let kind: TraceKind
    let value: Double?
    var body: some View {
        HStack(spacing: 4) {
            if let value, let grade = kind.grade(value) {
                ReadingMark(tone: grade.tone)
                let number = kind == .router ? Sample.ms(value, summary: true) :
                    value.formatted(.number.precision(.fractionLength(0...1)))
                Text(number + " " + unit)
            } else {
                Text("—").foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).monospacedDigit()
        .accessibilityElement(children: .combine)
        .help(kind.explanation)
    }

    private var unit: String {
        switch kind {
        case .clarity: "dB"
        case .router: "ms"
        default: "dBm"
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
