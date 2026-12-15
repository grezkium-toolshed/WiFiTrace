import CoreAudio
import Foundation

// Read Core Audio's device list and default routes only. No streams or device
// names. Object IDs are temporary lookup keys and never survive the sample.
struct AudioPeripherals {
    struct Snapshot {
        let external: Set<String>
        let input: String?
        let output: String?

        init?(devices: [AudioDeviceID], input: AudioDeviceID, output: AudioDeviceID,
              transport: (AudioDeviceID) -> UInt32?) {
            guard !devices.isEmpty, !devices.contains(kAudioObjectUnknown),
                  Set(devices).count == devices.count,
                  input == kAudioObjectUnknown || devices.contains(input),
                  output == kAudioObjectUnknown || devices.contains(output) else { return nil }

            var available = Set<String>()
            var source: String?
            var destination: String?
            for device in devices {
                guard let type = transport(device), type != kAudioDeviceTransportTypeUnknown else { return nil }
                let name: String
                switch type {
                case kAudioDeviceTransportTypeBuiltIn: name = "Built-in audio"
                case kAudioDeviceTransportTypeVirtual: name = "Virtual audio"
                case kAudioDeviceTransportTypeAggregate: name = "Aggregate audio"
                default:
                    guard let label = Self.externalName(type) else { continue }
                    name = label
                    available.insert(label)
                }
                if device == input { source = name }
                if device == output { destination = name }
            }
            self.external = available
            self.input = source
            self.output = destination
        }

        private static func externalName(_ type: UInt32) -> String? {
            switch type {
            case kAudioDeviceTransportTypeUSB: "USB audio"
            case kAudioDeviceTransportTypeHDMI: "HDMI audio"
            case kAudioDeviceTransportTypeDisplayPort: "DisplayPort audio"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth audio"
            case kAudioDeviceTransportTypeAirPlay: "AirPlay audio"
            case kAudioDeviceTransportTypeThunderbolt: "Thunderbolt audio"
            case kAudioDeviceTransportTypeFireWire: "FireWire audio"
            case kAudioDeviceTransportTypeAVB: "AVB audio"
            case kAudioDeviceTransportTypeContinuityCaptureWired: "Wired Continuity audio"
            case kAudioDeviceTransportTypeContinuityCaptureWireless: "Wireless Continuity audio"
            default: nil
            }
        }
    }

    private var previous: (snapshot: Snapshot, time: Date)?

    mutating func reset() {
        previous = nil
    }

    mutating func changes() -> [ActivityEvent] {
        changes(to: Self.read(), at: Date())
    }

    mutating func changes(to current: Snapshot?, at time: Date) -> [ActivityEvent] {
        let before = previous
        previous = current.map { ($0, time) }
        guard let before, let current, (0..<5.5).contains(time.timeIntervalSince(before.time)) else { return [] }

        let old = before.snapshot
        var events = old.external.subtracting(current.external).sorted().map {
            ActivityEvent(time: time, kind: .audioDisconnected, name: $0)
        }
        for name in current.external.subtracting(old.external).sorted() {
            events.append(.init(time: time, kind: .audioConnected, name: name))
        }
        if let source = current.input, let prior = old.input, source != prior {
            events.append(.init(time: time, kind: .audioInput, name: source))
        }
        if let destination = current.output, let prior = old.output, destination != prior {
            events.append(.init(time: time, kind: .audioOutput, name: destination))
        }
        return events
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func read() -> Snapshot? {
        guard let devices = deviceList(),
              let input = property(system, kAudioHardwarePropertyDefaultInputDevice),
              let output = property(system, kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        let snapshot = Snapshot(devices: devices, input: input, output: output) {
            property($0, kAudioDevicePropertyTransportType)
        }
        // A plug/unplug during the individual property reads can mix two lists.
        return deviceList() == devices ? snapshot : nil
    }

    private static func deviceList() -> [AudioDeviceID]? {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let stride = UInt32(MemoryLayout<AudioDeviceID>.stride)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size > 0, size.isMultiple(of: stride), size / stride <= 1024 else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size / stride))
        let complete = devices.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return false }
            return AudioObjectGetPropertyData(system, &address, 0, nil, &size, base) == noErr
                && size == buffer.count
        }
        return complete ? devices : nil
    }

    private static func property(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
