import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class Monitor {
    @ObservationIgnored private let sampler = RadioSampler()
    @ObservationIgnored private let gateway = GatewayProbe()
    @ObservationIgnored private let observer = ActivityObserver()
    @ObservationIgnored private let peripherals = PeripheralSampler()
    @ObservationIgnored private let workload = WorkloadSampler()
    @ObservationIgnored private let processes = ProcessStartSampler()
    let audit = ScanAudit()
    let flags: InvestigationFlags
    private let defaults: UserDefaults
    var investigation: InvestigationPane?
    struct Inspection: Identifiable {
        let id: Date
        var selection: GraphSelection?
    }
    var inspection: Inspection?
    var appFocus: String?
    var module: LiveModule = .all
    var menuMetric: MenuMetric {
        didSet { defaults.set(menuMetric.rawValue, forKey: "menuMetric"); statusChanged?() }
    }
    var directDashboard: Bool {
        didSet { defaults.set(directDashboard, forKey: "directDashboard"); statusChanged?() }
    }
    @ObservationIgnored var showPanel: (() -> Void)?
    @ObservationIgnored var quitApplication: () -> Void = { NSApp.terminate(nil) }
    var checkLogs: Bool {
        get { audit.enabled }
        set { audit.enabled = newValue && recordActivity && probeEnabled }
    }
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var lastAnalysis: Date?
    private(set) var pattern: PatternReport?
    private(set) var resultRhythm: Recurrence?
    var nextRhythm: Recurrence? {
        if let rhythm = pattern?.rhythm, rhythm.next != nil { return rhythm }
        return resultRhythm
    }
    private let archive: History
    @ObservationIgnored private var buffer: ArraySlice<Sample> = []
    @ObservationIgnored private var recording: ArraySlice<Sample>?
    private(set) var reviewName: String?
    private(set) var sourceID = UUID()
    private(set) var loadingRecording = false
    private(set) var clearing = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored var statusChanged: (() -> Void)?
    @ObservationIgnored var visible = true { didSet { if visible { refresh() } } }
    private(set) var paused = false
    private(set) var sleeping = false
    private(set) var ready = false
    private(set) var failure: String?
    private(set) var latest: Sample?
    private(set) var recentFlag: Analysis.Kind?
    @ObservationIgnored private var lastFlag: Date?
    private(set) var timeline = Timeline()
    private(set) var wantsMarker = false
    private(set) var inspectingUntil: Date?
    private(set) var canLookBack = false
    var span: Span = .minutes { didSet { refresh() } }
    var level: Int {
        didSet { defaults.set(level, forKey: "noiseLevel"); statusChanged?() }
    }
    var recordActivity: Bool {
        didSet {
            defaults.set(!recordActivity, forKey: "omitActivity")
            if !recordActivity { audit.enabled = false }
            if ready { restart() }
        }
    }
    var probeEnabled: Bool {
        didSet {
            defaults.set(!probeEnabled, forKey: "noProbe")
            if !probeEnabled {
                audit.enabled = false
                Task { await gateway.stop() }
            }
            restart()
        }
    }
    var trafficEnabled: Bool {
        didSet {
            defaults.set(!trafficEnabled, forKey: "omitTraffic")
            if ready { restart() }
        }
    }
    var pinWindow = false { didSet { window?.level = pinWindow ? .floating : .normal } }
    @ObservationIgnored weak var window: NSWindow?

    var running: Bool { ready && !paused && !sleeping && !clearing }
    var live: Bool { inspectingUntil == nil }
    var highNoise: Bool { latest?.radio.noise.map { $0 >= level } ?? false }

    init(defaults: UserDefaults = .standard, archive: History = History()) {
        self.defaults = defaults
        self.archive = archive
        flags = InvestigationFlags(defaults: defaults)
        menuMetric = MenuMetric(rawValue: defaults.string(forKey: "menuMetric") ?? "") ?? .noise
        directDashboard = defaults.bool(forKey: "directDashboard")
        level = defaults.object(forKey: "noiseLevel") as? Int ?? -80
        probeEnabled = !defaults.bool(forKey: "noProbe")
        // History can outlive a preference reset. Only a saved choice may
        // enable new recording of app, process and device names.
        let omitted = defaults.object(forKey: "omitActivity") as? Bool
        recordActivity = omitted == false
        // Older versions grouped traffic with activity. Honor a prior opt-out.
        trafficEnabled = !((defaults.object(forKey: "omitTraffic") as? Bool) ?? omitted ?? false)
    }

    @discardableResult
    func start() -> Task<Void, Never> {
        Task {
            do {
                buffer = try await archive.recent()[...]
            } catch {
                failure = "Saved history could not be loaded. New readings remain visible."
            }
            if defaults.object(forKey: "omitTraffic") == nil {
                defaults.set(!trafficEnabled, forKey: "omitTraffic")
            }
            ready = true
            flags.prune(before: Date().addingTimeInterval(-History.retention))
            refresh()
            restart()
        }
    }

    func pauseOrResume() {
        paused.toggle()
        if !paused { inspectingUntil = nil }
        restart()
    }

    func sleep(_ value: Bool) {
        guard sleeping != value else { return }
        sleeping = value
        restart()
    }

    func quit() {
        observer.observe(false)
        audit.reset()
        analysisTask?.cancel()
        loop?.cancel()
        loop = nil
        Task { await sampler.observe(false) }
    }

    private func restart() {
        generation += 1
        let id = generation
        loop?.cancel()
        loop = nil
        audit.reset()
        analysisTask?.cancel()
        analysisTask = nil
        lastAnalysis = nil
        pattern = nil
        resultRhythm = nil
        if running { latest = nil }
        observer.observe(running && recordActivity)
        statusChanged?()
        guard running else {
            wantsMarker = false
            Task {
                guard generation == id else { return }
                await sampler.observe(false)
                await processes.reset()
                await gateway.stop()
            }
            return
        }
        loop = Task { [weak self] in
            guard let self else { return }
            await gateway.stop()
            await peripherals.reset()
            await workload.reset()
            guard generation == id && !Task.isCancelled else { return }
            await processes.reset()
            await sampler.observe(recordActivity)
            while !Task.isCancelled && generation == id {
                let next = ContinuousClock.now.advanced(by: .seconds(2))
                let (radio, interface) = await sampler.read()
                guard generation == id, !Task.isCancelled else { break }
                var time = Date()
                let displays = Displays.current()
                var activity: Activity?
                var traffic: Sample.Traffic?
                var starts: [ProcessStart]?
                if recordActivity {
                    async let devices = peripherals.changes()
                    let activitySample = await processes.read()
                    let load = await workload.read(interface: trafficEnabled ? interface : nil, pids: activitySample.pids)
                    let changes = await devices
                    time = Date()
                    let wifi = await sampler.notifications(for: interface, through: time)
                    guard generation == id, !Task.isCancelled else { break }
                    activity = observer.capture(at: time, devices: changes, workload: load)
                    starts = activitySample.starts
                    activity?.evidence = ProcessEvidence(
                        starts: starts?.map { ProcessEvent(time: $0.time, name: $0.name, parent: $0.parent) },
                        updates: wifi.updates, handoffs: wifi.handoffs
                    )
                } else if trafficEnabled {
                    let load = await workload.read(interface: interface, pids: [])
                    guard generation == id, !Task.isCancelled else { break }
                    traffic = Sample.Traffic(load)
                }
                var result: GatewayReading = probeEnabled ? .unavailable : .disabled
                if let interface, probeEnabled { result = await gateway.measure(interfaceName: interface) }
                guard generation == id, !Task.isCancelled else { break }
                var sample = Sample(time: time, radio: radio, displays: displays, gateway: result)
                if recordActivity && probeEnabled {
                    activity?.evidence?.requests = audit.capture(starts, sample: sample)
                }
                sample.activity = activity
                sample.traffic = traffic
                sample.marked = wantsMarker
                wantsMarker = false
                if let last = buffer.last, last.time >= time { buffer.removeAll { $0.time >= time } }
                buffer.append(sample)
                let cutoff = time.addingTimeInterval(-History.retention)
                flags.prune(before: cutoff)
                while let first = buffer.first, first.time < cutoff { buffer.removeFirst() }
                if buffer.startIndex > 1800 { buffer = Array(buffer)[...] }
                latest = sample
                updateFlag(sample)
                updatePattern(sample)
                if visible && recording == nil && (live || (inspectingUntil ?? time) < cutoff.addingTimeInterval(Double(span.rawValue))) {
                    refresh()
                }
                statusChanged?()
                do { try await archive.append(sample) }
                catch { failure = "History could not be saved. Readings are still available in this session." }
                try? await Task.sleep(until: next, tolerance: .milliseconds(50))
            }
        }
    }

    // Analyze the rolling history on a utility thread, even with the window
    // closed. Never attribute private live activity to an imported recording.
    private func updatePattern(_ sample: Sample) {
        guard probeEnabled || recordActivity, analysisTask == nil else { return }
        let elapsed = lastAnalysis.map { sample.time.timeIntervalSince($0) }
        if let elapsed, (0..<15).contains(elapsed),
           sample.activity?.evidence?.requests?.isEmpty != false { return }
        lastAnalysis = sample.time
        let slice = buffer, id = generation, probing = probeEnabled, observing = recordActivity
        analysisTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                let rows = Array(slice)
                return (probing ? PatternReport.find(in: rows) : nil,
                        observing ? Recurrence.resultUpdates(in: rows) : nil)
            }.value
            guard let self, !Task.isCancelled, generation == id else { return }
            pattern = result.0
            resultRhythm = result.1
            analysisTask = nil
            statusChanged?()
        }
    }

    func mark() {
        guard running else { return }
        wantsMarker = true
        if recording == nil { goLive() }
    }

    private func updateFlag(_ sample: Sample) {
        if let lastFlag, !(0...20).contains(sample.time.timeIntervalSince(lastFlag)) {
            recentFlag = nil
        }
        let rows = Array(buffer.suffix(9))
        let previous = rows.dropLast().last
        var flag: Analysis.Kind?
        if let previous, sample.time.timeIntervalSince(previous.time) < 5.5 {
            if previous.radio.state == .connected && [.off, .disconnected].contains(sample.radio.state) {
                flag = .offline
            } else if let step = Analysis.noiseStep(in: rows, at: rows.count - 2) {
                flag = step.after > step.before ? .louder : .quieter
            } else if (previous.latency ?? 0) >= 200 && (sample.latency ?? 0) >= 200 {
                flag = .delay
            }
        }
        if sample.probe == .timeout || (sample.latency ?? 0) >= 500 { flag = .delay }
        if let flag { recentFlag = flag; lastFlag = sample.time }
    }

    func goLive() { inspectingUntil = nil; refresh() }
    func snapshot() -> [Sample] { Array(recording ?? buffer) }

    var recordedRange: ClosedRange<Date>? {
        let source = recording ?? buffer
        guard let first = source.first, let last = source.last else { return nil }
        return first.time...last.time
    }

    func moment(at center: Date) -> MomentEvidence {
        let window = MomentEvidence.window(around: center)
        return MomentEvidence(rows: inspectionRows(in: window), window: window)
    }

    // Include a preceding point for transitions and the later samples where
    // a delayed Wi-Fi log check can have stored earlier event timestamps.
    func inspectionRows(in window: ClosedRange<Date>) -> [Sample] {
        let source = recording ?? buffer
        var left = source.startIndex, right = source.endIndex
        let start = window.lowerBound
        while left < right {
            let mid = left + (right - left) / 2
            if source[mid].time < start { left = mid + 1 } else { right = mid }
        }
        left = max(source.startIndex, left - 1)
        let end = window.upperBound.addingTimeInterval(MomentEvidence.deliveryDelay)
        let after = source[left...].firstIndex { $0.time > end } ?? source.endIndex
        return Array(source[left..<min(source.endIndex, after + 1)])
    }

    // The status item always reflects the live recorder. The dashboard can
    // independently inspect an old sample, a longer range or an imported file.
    func recentSamples(_ seconds: TimeInterval = 300) -> [Sample] {
        guard let last = latest else { return [] }
        let from = last.time.addingTimeInterval(-seconds)
        return buffer.suffix(Int(seconds) + 2).filter { $0.time >= from }
    }

    func show(_ module: LiveModule) {
        investigation = nil
        self.module = module
    }

    func openDashboard() {
        guard reviewName == nil, !loadingRecording, inspection == nil else { return }
        show(.all)
    }

    // The menu bar shows a live five-minute window. Keep a separate, open
    // recording intact when the user asks to bring that window forward.
    func openFromPanel(_ module: LiveModule, pane: InvestigationPane?) {
        guard reviewName == nil, !loadingRecording, inspection == nil else { return }
        if let pane {
            investigation = pane
        } else {
            inspectingUntil = nil
            span = .minutes
            show(module)
        }
    }

    func focus(_ moment: Date) {
        let source = recording ?? buffer
        guard let last = source.last, let first = source.first,
              moment >= first.time.addingTimeInterval(-3.5), moment <= last.time else { return }
        let end = moment.addingTimeInterval(Double(Span.minutes.rawValue) / 2)
        inspectingUntil = end < last.time ? end : nil
        span = .minutes
    }
    func page(_ direction: Int) {
        let source = recording ?? buffer
        guard let last = source.last, let first = source.first else { return }
        let proposed = (inspectingUntil ?? last.time).addingTimeInterval(Double(direction * span.rawValue))
        let end = max(first.time.addingTimeInterval(Double(span.rawValue)), proposed)
        inspectingUntil = end >= last.time ? nil : end
        refresh()
    }

    private func refresh() {
        let source = recording ?? buffer
        let latestTime = source.last?.time ?? Date()
        let duration = Double(span.rawValue)
        if let target = inspectingUntil, let first = source.first {
            let end = max(target, first.time.addingTimeInterval(duration))
            inspectingUntil = end >= latestTime ? nil : end
        }
        let end = inspectingUntil ?? latestTime
        let start = end.addingTimeInterval(-duration)
        canLookBack = source.first.map { $0.time < start } ?? false
        var lower = source.startIndex
        var upper = source.endIndex
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if source[mid].time < start { lower = mid + 1 } else { upper = mid }
        }
        let slice = source[lower...].prefix { $0.time <= end }
        timeline = Timeline(Array(slice), end: end, span: duration)
    }

    func openRecording() {
        guard !loadingRecording, !clearing, inspection == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.title = "Review WiFiTrace CSV"
        panel.message = "This opens a read-only recording. Live readings stay separate."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        review(url)
    }

    @discardableResult
    func review(_ url: URL) -> Task<Void, Never>? {
        guard inspection == nil, !loadingRecording, !clearing, url.isFileURL,
              url.pathExtension.lowercased() == "csv" else { return nil }
        loadingRecording = true
        return Task {
            defer { loadingRecording = false }
            do {
                let samples = try await Task.detached(priority: .userInitiated) { try Recording.read(url) }.value
                guard let last = samples.last, let first = samples.first else { return }
                resetSourceSelection()
                recording = samples[...]
                reviewName = url.lastPathComponent
                inspectingUntil = nil
                let duration = last.time.timeIntervalSince(first.time)
                span = Span.allCases.first { Double($0.rawValue) >= duration } ?? .day
            } catch {
                failure = "Could not open this recording. Choose an unmodified WiFiTrace CSV."
            }
        }
    }

    // Two files may have the same name. Invalidate all source-specific
    // views and captured analysis when replacing the underlying rows.
    private func resetSourceSelection() {
        sourceID = UUID()
        inspection = nil
        investigation = nil
        appFocus = nil
    }

    func dismissRecording() {
        guard !loadingRecording else { return }
        resetSourceSelection()
        recording = nil
        reviewName = nil
        inspectingUntil = nil
        span = .minutes
    }

    var canExport: Bool { !loadingRecording && !clearing && !timeline.rows.isEmpty }

    func export() {
        guard canExport else { return }
        let rows = timeline.rows
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd-HHmmss"
        panel.nameFieldStringValue = "WiFiTrace-" + format.string(from: timeline.end) + ".csv"
        panel.title = "Export visible readings"
        panel.message = "Includes radio readings, router timing, markers and display modes in UTC. App names, USB events and workload data stay private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try History.csv(rows).write(to: url, atomically: true, encoding: .utf8)
                }.value
            } catch { failure = "Could not save the CSV. Try another location." }
        }
    }

    func clear() {
        guard ready, !clearing, !loadingRecording, recording == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Clear WiFiTrace history?"
        alert.informativeText = "All local samples, markers, investigation flags and custom app names will be removed. Exported files are unaffected."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear history").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        clearing = true
        let previous = loop
        restart()
        Task {
            await previous?.value
            defer { clearing = false; restart() }
            do {
                try await archive.clear()
                resetSourceSelection()
                flags.clear()
                buffer = []
                latest = nil
                recentFlag = nil
                lastFlag = nil
                wantsMarker = false
                failure = nil
                goLive()
                statusChanged?()
            } catch { failure = "History could not be cleared." }
        }
    }
    func dismissError() { failure = nil }
}
