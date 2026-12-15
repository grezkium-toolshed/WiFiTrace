import SwiftUI

extension InvestigationPane {
    var symbol: String {
        switch self {
        case .apps: "square.stack.3d.up"
        case .timings: "clock"
        case .incidents: "exclamationmark.triangle"
        case .activity: "list.bullet.rectangle"
        }
    }
}

struct WorkspaceSidebar: View {
    @Bindable var monitor: Monitor
    private enum Page: Hashable {
        case module(LiveModule), investigate(InvestigationPane)
    }

    private var selection: Binding<Page?> {
        Binding {
            if let pane = monitor.investigation { return .investigate(pane) }
            return .module(monitor.module)
        } set: { chosen in
            switch chosen {
            case let .module(module): monitor.show(module)
            case let .investigate(pane): monitor.investigation = pane
            case nil: break
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 31, height: 31)
                Text("WiFiTrace").font(.system(size: 16, weight: .semibold))
            }.padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 14)
            List(selection: selection) {
                Section("Monitor") {
                    ForEach(LiveModule.allCases) { module in
                        Label(module.rawValue, systemImage: module.symbol)
                            .padding(.vertical, 3).tag(Page.module(module))
                    }
                }
                Section("Investigate") {
                    ForEach(InvestigationPane.allCases, id: \.self) { pane in
                        Label(pane.rawValue, systemImage: pane.symbol)
                            .badge(flagCount(pane))
                            .padding(.vertical, 3).tag(Page.investigate(pane))
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .disabled(!monitor.ready || monitor.loadingRecording || monitor.clearing)
            Spacer(minLength: 0)
            if let rhythm = monitor.nextRhythm, let next = rhythm.next,
               monitor.reviewName == nil, monitor.running {
                Button {
                    monitor.investigation = .timings
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(monitor.pattern?.rhythm.next == nil ? "Wi-Fi · \(rhythm.interval)" :
                                rhythm.supported ? "Every \(rhythm.interval)" : "Possible \(rhythm.interval)", systemImage: "repeat")
                            .font(.callout.weight(.medium)).foregroundStyle(TraceInk.delay)
                        Text("Watch around " + next.formatted(.dateTime.hour().minute().second()))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 14).padding(.bottom, 13)
            }
            Divider().padding(.horizontal, 12)
            Button { monitor.showPanel?() } label: {
                Label("Quick View", systemImage: "menubar.rectangle")
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(16).help("Show the live menu bar panel")
        }
        .frame(width: 174)
        .background(.regularMaterial)
    }

    private func flagCount(_ pane: InvestigationPane) -> Int {
        guard monitor.reviewName == nil else { return 0 }
        switch pane {
        case .apps: return monitor.flags.apps.count
        case .timings: return monitor.flags.moments.count
        default: return 0
        }
    }
}
