import Foundation
import IOKit

actor PeripheralSampler {
    private var previous: [UInt64: String]?
    private var inputs: [UInt64: String]?
    private var audio = AudioPeripherals()
    private var lastCheck: Date?

    func reset() {
        previous = nil
        inputs = nil
        audio.reset()
        lastCheck = nil
    }

    func changes() -> [ActivityEvent] {
        if let lastCheck, !(0..<5.5).contains(Date().timeIntervalSince(lastCheck)) { reset() }
        let usb = Self.devices("IOUSBHostDevice", reusing: previous ?? [:], describe: Self.productName)
        let hid = Self.devices("IOHIDDevice", reusing: inputs ?? [:], describe: Self.bluetoothInput)
        let now = Date()
        lastCheck = now
        var changes = Self.diff(previous, usb, at: now, added: .usbConnected, removed: .usbDisconnected)
        changes += Self.diff(inputs, hid, at: now, added: .bluetoothConnected, removed: .bluetoothDisconnected)
        previous = usb
        inputs = hid
        return changes + audio.changes()
    }

    static func diff(_ before: [UInt64: String]?, _ current: [UInt64: String]?, at time: Date,
                     added: ActivityEvent.Kind, removed: ActivityEvent.Kind) -> [ActivityEvent] {
        guard let before, let current else { return [] }
        let disconnected = before.filter { current[$0.key] == nil }.values.sorted()
        let connected = current.filter { before[$0.key] == nil }.values.sorted()
        return disconnected.map { .init(time: time, kind: removed, name: $0) }
            + connected.map { .init(time: time, kind: added, name: $0) }
    }

    private static func devices(_ serviceClass: String, reusing known: [UInt64: String],
                                describe: (io_service_t) -> String?) -> [UInt64: String]? {
        guard let matching = IOServiceMatching(serviceClass) else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        guard iterator != 0 else { return [:] }
        defer { IOObjectRelease(iterator) }

        var result: [UInt64: String] = [:]
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return nil }
            result[id] = known[id] ?? describe(service)
        }
        // A registry change during enumeration can invalidate a partial snapshot.
        return IOIteratorIsValid(iterator) != 0 ? result : nil
    }

    // Read registry categories only. No pairing, discovery, input monitoring,
    // device names or Bluetooth addresses are needed.
    private static func bluetoothInput(_ service: io_service_t) -> String? {
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        guard let transport = property("Transport") as? String,
              transport == "Bluetooth" || transport == "BluetoothLowEnergy",
              let page = property("PrimaryUsagePage") as? Int,
              let usage = property("PrimaryUsage") as? Int else { return nil }
        // Generic Desktop and Digitizers usage IDs from IOHIDUsageTables.h.
        switch (page, usage) {
        case (1, 2): return "Mouse"
        case (1, 4), (1, 5), (1, 8): return "Controller"
        case (1, 6), (1, 7): return "Keyboard"
        case (13, 5): return "Trackpad"
        default: return nil
        }
    }

    private static let labelCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".()-"))

    private static func productName(of service: io_service_t) -> String {
        for key in ["kUSBProductString", "USB Product Name"] {
            guard let product = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String else { continue }
            let cleaned = String(product.unicodeScalars.prefix(96).map {
                labelCharacters.contains($0) ? Character($0) : " "
            })
            let label = cleaned.split(separator: " ").joined(separator: " ").prefix(48)
            if let first = label.first, (first.isLetter || first.isNumber), label.contains(where: \.isLetter) {
                return String(label)
            }
        }
        return "USB device"
    }
}
