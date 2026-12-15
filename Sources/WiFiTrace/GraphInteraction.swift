import SwiftUI

/// The dashboard keeps showing this timeline while the live recorder advances.
struct GraphBrush {
    let timeline: Timeline
    let selection: GraphSelection
}

struct RangeActions {
    @Binding var brush: GraphBrush?
    let inspect: (GraphSelection) -> Void
}

struct GraphInteraction: ViewModifier {
    let timeline: Timeline
    let kind: TraceKind
    let leading: CGFloat
    let width: CGFloat
    let ranges: RangeActions?
    let tap: (CGPoint) -> Void

    @GestureState private var pressing = false
    @State private var origin: Timeline?
    @State private var moved = false

    @ViewBuilder func body(content: Content) -> some View {
        if let ranges {
            content
                .overlay {
                    if let brush = ranges.brush { highlight(brush.selection) }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($pressing) { _, state, _ in state = true }
                    .onChanged { drag in
                        if origin == nil { origin = timeline }
                        // Clearing the brush with Escape cancels the rest of this drag.
                        guard !moved || ranges.brush != nil else { return }
                        guard abs(drag.translation.width) >= Self.threshold || moved else { return }
                        if let brush = selection(drag) {
                            moved = true
                            ranges.brush = brush
                        }
                    }
                    .onEnded { drag in
                        defer { reset(ranges) }
                        if moved {
                            guard ranges.brush != nil, abs(drag.translation.width) >= Self.threshold,
                                  let brush = selection(drag) else { return }
                            ranges.inspect(brush.selection)
                        } else if abs(drag.translation.height) < Self.threshold && abs(drag.translation.width) < Self.threshold {
                            tap(drag.startLocation)
                        }
                    })
                .onChange(of: pressing) { if !pressing { reset(ranges) } }
                .onDisappear { reset(ranges) }
        } else {
            content.contentShape(Rectangle()).onTapGesture(perform: tap)
        }
    }

    private static let threshold: CGFloat = 4

    private func selection(_ drag: DragGesture.Value) -> GraphBrush? {
        let trace = origin ?? timeline
        guard let range = GraphSelection(kind: kind, timeline: trace,
                                        from: (drag.startLocation.x - leading) / width,
                                        to: (drag.location.x - leading) / width) else { return nil }
        return GraphBrush(timeline: trace, selection: range)
    }

    private func reset(_ ranges: RangeActions) {
        if moved { ranges.brush = nil }
        moved = false
        origin = nil
    }

    private func highlight(_ selection: GraphSelection) -> some View {
        Canvas { context, size in
            let primary = selection.kind == kind
            let x = leading + width * selection.window.lowerBound.timeIntervalSince(timeline.start) / timeline.duration
            let w = width * selection.duration / timeline.duration
            let selectionRect = CGRect(x: x, y: 1, width: w, height: max(0, size.height - 2))
            let color = Color.accentColor
            context.fill(Path(selectionRect), with: .color(color.opacity(primary ? 0.19 : 0.085)))
            for edge in [x, x + w] {
                let rule = CGRect(x: edge - 0.5, y: 1, width: 1, height: selectionRect.height)
                context.fill(Path(rule), with: .color(color.opacity(primary ? 1 : 0.62)))
                if primary {
                    let grip = CGRect(x: edge - 2, y: size.height / 2 - 7, width: 4, height: 14)
                    let handle = Path(roundedRect: grip, cornerRadius: 2)
                    context.stroke(handle, with: .color(.white.opacity(0.9)), lineWidth: 2)
                    context.fill(handle, with: .color(color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
