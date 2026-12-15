import Foundation
import CoreGraphics
import CoreWLAN

struct Radio: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case connected, disconnected, off, unavailable }
    var state: State
    var noise: Int?
    var signal: Int?
    var txMbps: Double?
    var channel: Int?
    var band: String?
    var width: Int?

    var connectionLabel: String {
        switch state {
        case .unavailable: return "Wi-Fi unavailable"
        case .off: return "Wi-Fi is off"
        case .disconnected: return "No Wi-Fi connection"
        case .connected:
            return [band, channel.map { "Ch \($0)" }, width.map { "\($0) MHz" }]
                .compactMap { $0 }.joined(separator: "  ·  ")
        }
    }

    // CoreWLAN reports 0 on error, including for RSSI on some active links.
    static func decibels(_ value: Int) -> Int? {
        (-127 ..< 0).contains(value) ? value : nil
    }

    var validSignal: Int? { state == .connected ? signal.flatMap(Self.decibels) : nil }
    var validNoise: Int? { state == .connected ? noise.flatMap(Self.decibels) : nil }
    var clarity: Int? {
        guard let validSignal, let validNoise else { return nil }
        return validSignal - validNoise
    }
}

struct Displays: Codable, Equatable, Sendable {
    struct Mode: Codable, Equatable, Sendable {
        let width: Int
        let height: Int
        let hertz: Int?
        var label: String {
            "\(width) × \(height)" + (hertz.map { " at \($0) Hz" } ?? "")
        }
    }
    let builtIn: Bool
    let external: [Mode]
    var activeExternal: Bool { !external.isEmpty }
    var description: String {
        if external.isEmpty { return builtIn ? "Built-in only" : "Displays asleep" }
        if external.count > 1 { return "\(external.count) external displays" }
        return "External" + (external.first?.hertz.map { " · \($0) Hz" } ?? "")
    }

    static func current() -> Displays? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success, count > 0 else { return nil }
        var internalActive = false
        var modes = [Mode]()
        for id in ids.prefix(Int(count)) where CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0 {
            if CGDisplayIsBuiltin(id) != 0 {
                internalActive = true
            } else {
                guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
                let rate = mode.refreshRate
                modes.append(.init(width: mode.pixelWidth, height: mode.pixelHeight,
                                   hertz: rate.isFinite && rate > 0 && rate < 10000 ? Int(rate.rounded()) : nil))
            }
        }
        return Displays(builtIn: internalActive, external: modes.sorted { $0.label < $1.label })
    }
}

struct Sample: Codable, Equatable, Sendable, Identifiable {
    enum Probe: String, Codable, Sendable { case reply, timeout, unavailable, disabled }
    let time: Date
    let radio: Radio
    let displays: Displays?
    var latency: Double?
    var probe: Probe
    var marked = false
    // Older history and shareable CSV recordings have no private activity data.
    var activity: Activity?
    // When named activity is off, keep only the two interface counters.
    // They never imply coverage of process or device activity.
    struct Traffic: Codable, Equatable, Sendable {
        let received: Double
        let sent: Double
        init?(_ load: Workload?) {
            guard let received = load?.receivedPerSecond, let sent = load?.sentPerSecond else { return nil }
            self.received = received
            self.sent = sent
        }
    }
    var traffic: Traffic?
    var receivedPerSecond: Double? { traffic?.received ?? activity?.workload?.receivedPerSecond }
    var sentPerSecond: Double? { traffic?.sent ?? activity?.workload?.sentPerSecond }
    var id: Date { time }

    init(time: Date, radio: Radio, displays: Displays?, gateway: GatewayReading) {
        self.time = time
        self.radio = radio
        self.displays = displays
        switch gateway {
        case .reply(let ms) where ms.isFinite && ms >= 0: latency = ms; probe = .reply
        case .timeout: probe = .timeout
        case .disabled: probe = .disabled
        default: probe = .unavailable
        }
    }

    var delayDescription: String {
        switch probe {
        case .timeout: return "Timeout"
        case .disabled: return "Off"
        case .unavailable: return "Unavailable"
        case .reply: return latency.map { Self.ms($0) + " ms" } ?? "—"
        }
    }
    static func ms(_ value: Double, summary: Bool = false) -> String {
        // Avoid displaying "50 ms · Quick" for a reading just below 50 ms.
        if [50.0, 100, 200].contains(where: { value < $0 && value.rounded() == $0 }) {
            return value.formatted(.number.rounded(rule: .down).precision(.fractionLength(1)))
        }
        if summary { return value.formatted(.number.precision(.fractionLength(0...1))) }
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)))
    }
}

actor RadioSampler {
    private let client = CWWiFiClient.shared()
    private var events: WiFiEvents?
    private var scans = false
    private var handoffs = false
    private var retry = Date.distantPast

    func observe(_ enabled: Bool) {
        if events != nil {
            try? client.stopMonitoringAllEvents()
            client.delegate = nil
        }
        events = nil
        scans = false
        handoffs = false
        guard enabled else { return }
        let mailbox = WiFiEvents()
        client.delegate = mailbox
        events = mailbox
        registerMissingEvents()
    }

    private func registerMissingEvents() {
        // Registration can be denied on some systems. Never fall back to a live scan.
        if !scans {
            do { try client.startMonitoringEvent(with: .scanCacheUpdated); scans = true } catch {}
        }
        if !handoffs {
            do { try client.startMonitoringEvent(with: .bssidDidChange); handoffs = true } catch {}
        }
        retry = Date().addingTimeInterval(60)
    }

    func notifications(for interface: String?, through time: Date) -> WiFiEvents.Batch {
        guard let events else { return .init() }
        guard var batch = events.take(for: interface, through: time) else {
            if time >= retry { observe(true) }
            return .init()
        }
        if !scans { batch.updates = nil }
        if !handoffs { batch.handoffs = nil }
        if (!scans || !handoffs) && time >= retry { registerMissingEvents() }
        return batch
    }

    func read() -> (Radio, String?) {
        guard let wifi = client.interface() else { return (.init(state: .unavailable), nil) }
        guard wifi.powerOn() else { return (.init(state: .off), nil) }
        guard let channel = wifi.wlanChannel(), channel.channelNumber > 0 else {
            return (.init(state: .disconnected), nil)
        }
        let noise = Radio.decibels(wifi.noiseMeasurement())
        let signal = Radio.decibels(wifi.rssiValue())
        let rate = wifi.transmitRate()
        let band = [1: "2.4 GHz", 2: "5 GHz", 3: "6 GHz"][channel.channelBand.rawValue]
        let width = [1: 20, 2: 40, 3: 80, 4: 160][channel.channelWidth.rawValue]
        return (Radio(state: .connected, noise: noise, signal: signal,
                      txMbps: rate.isFinite && rate > 0 ? rate : nil, channel: channel.channelNumber,
                      band: band, width: width), wifi.interfaceName)
    }
}
