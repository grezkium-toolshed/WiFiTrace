import AppKit
import IOKit.ps

// Events have a direction. A device arriving and leaving are distinct clues.
struct ActivityEvent: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case launch, exit, usbConnected, usbDisconnected, power, mount, unmount
        case bluetoothConnected, bluetoothDisconnected, audioConnected, audioDisconnected, audioInput, audioOutput
        case screen, channel, marker, scanResults, scanRequest, handoff
    }
    let time: Date
    let kind: Kind
    let name: String
    var isPeripheral: Bool {
        switch kind {
        case .usbConnected, .usbDisconnected, .bluetoothConnected, .bluetoothDisconnected,
             .audioConnected, .audioDisconnected, .audioInput, .audioOutput,
             .mount, .unmount, .power, .screen: true
        default: false
        }
    }
    var description: String {
        switch kind {
        case .launch: "\(name) opened"
        case .exit: "\(name) quit"
        case .usbConnected: "USB connected · \(name)"
        case .usbDisconnected: "USB disconnected · \(name)"
        case .bluetoothConnected: "Bluetooth input appeared · \(name)"
        case .bluetoothDisconnected: "Bluetooth input disappeared · \(name)"
        case .audioConnected: "Audio available · \(name)"
        case .audioDisconnected: "Audio unavailable · \(name)"
        case .audioInput: "Default audio input · \(name)"
        case .audioOutput: "Default audio output · \(name)"
        case .power: "Power · \(name)"
        case .mount: "Volume mounted"
        case .unmount: "Volume unmounted"
        case .screen, .channel: name
        case .marker: "Marker"
        case .scanResults: "Wi-Fi results updated"
        case .scanRequest: "\(name) requested a Wi-Fi scan"
        case .handoff: "Wi-Fi access point changed"
        }
    }
    var symbol: String {
        switch kind {
        case .launch: "app.badge"
        case .exit: "xmark.app"
        case .usbConnected, .usbDisconnected: "cable.connector"
        case .bluetoothConnected, .bluetoothDisconnected: "keyboard"
        case .audioConnected, .audioDisconnected: "hifispeaker"
        case .audioInput: "mic"
        case .audioOutput: "speaker.wave.2"
        case .power: "bolt"
        case .mount, .unmount: "externaldrive"
        case .screen: "display"
        case .channel: "wifi"
        case .marker: "flag.fill"
        case .scanResults: "dot.radiowaves.left.and.right"
        case .scanRequest: "antenna.radiowaves.left.and.right"
        case .handoff: "arrow.triangle.swap"
        }
    }
    static func label(_ name: String) -> String {
        let cleaned = name.unicodeScalars.prefix(96).map {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? Character(" ") : Character($0)
        }
        let text = String(cleaned).split(separator: " ").joined(separator: " ")
        return text.isEmpty ? "Unknown app" : String(text.prefix(56))
    }
}

struct Activity: Codable, Equatable, Sendable {
    let events: [ActivityEvent]
    let workload: Workload?
    let power: String?
    var evidence: ProcessEvidence?
}

@MainActor
final class ActivityObserver: NSObject {
    private var pending = [ActivityEvent]()
    private var power: String?
    private var active = false

    func observe(_ enabled: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        center.removeObserver(self)
        pending.removeAll()
        power = nil
        active = enabled
        guard enabled else { return }
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            center.addObserver(self, selector: #selector(notice(_:)), name: event, object: nil)
        }
    }

    @objc private func notice(_ notification: Notification) {
        guard active && pending.count < 64 else { return }
        if notification.name == NSWorkspace.didMountNotification || notification.name == NSWorkspace.didUnmountNotification {
            // A disk image can produce the same event. Don't read mount paths or volume labels.
            let mounted = notification.name == NSWorkspace.didMountNotification
            pending.append(.init(time: Date(), kind: mounted ? .mount : .unmount, name: ""))
            return
        }
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy != .prohibited, let displayName = app.localizedName else { return }
        let opened = notification.name == NSWorkspace.didLaunchApplicationNotification
        pending.append(.init(time: Date(), kind: opened ? .launch : .exit, name: ActivityEvent.label(displayName)))
    }

    func capture(at time: Date, devices: [ActivityEvent], workload: Workload?) -> Activity {
        var events = pending.filter { $0.time <= time && time.timeIntervalSince($0.time) < 6 }
        pending.removeAll { $0.time <= time }
        if let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() {
            let name = type as String
            if let power, power != name { events.append(.init(time: time, kind: .power, name: name)) }
            power = name
        }
        events.append(contentsOf: devices.prefix(48))
        return Activity(events: events, workload: workload, power: power)
    }
}

extension Workload {
    var cpuLabel: String? {
        guard let name = cpuName, let cpuPercent else { return nil }
        return "\(ActivityEvent.label(name)) · \(Int(cpuPercent.rounded()))%"
    }
    static func rate(_ bytes: Double?) -> String {
        guard let bytes, bytes.isFinite, bytes >= 0 else { return "—" }
        let units: (Double, String) = bytes >= 1e6 ? (bytes / 1e6, "MB/s")
            : bytes >= 1000 ? (bytes / 1000, "kB/s") : (bytes, "B/s")
        let decimals = units.0 < 10 && bytes >= 1000 ? 1 : 0
        return units.0.formatted(.number.precision(.fractionLength(decimals))) + " " + units.1
    }
}

extension Sample {
    // All timelines, including recordings without machine context, use the same transitions.
    func changes(after previous: Sample?) -> [ActivityEvent] {
        var changes = activity?.events ?? []
        if let evidence = activity?.evidence {
            for date in evidence.updates ?? [] {
                changes.append(.init(time: date, kind: .scanResults, name: ""))
            }
            for date in evidence.handoffs ?? [] {
                changes.append(.init(time: date, kind: .handoff, name: ""))
            }
            for request in evidence.requests ?? [] {
                changes.append(.init(time: request.time, kind: .scanRequest, name: request.label))
            }
        }
        if let previous, time.timeIntervalSince(previous.time) < 5.5 {
            if let before = previous.displays, let after = displays, before != after {
                changes.append(.init(time: time, kind: .screen, name: after.description))
            }
            if previous.radio.state != radio.state || previous.radio.channel != radio.channel ||
                previous.radio.band != radio.band || previous.radio.width != radio.width {
                changes.append(.init(time: time, kind: .channel, name: radio.connectionLabel))
            }
        }
        if marked { changes.append(.init(time: time, kind: .marker, name: "")) }
        return changes
    }
}
