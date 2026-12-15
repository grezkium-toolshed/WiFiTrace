import Foundation
import IOKit

struct PeripheralChange: Sendable {
    let name: String
    let connected: Bool
}

actor PeripheralSampler {
    private var previous: [UInt64: String]?

    func reset() {
        previous = nil
    }

    func changes() -> [PeripheralChange] {
        let before = previous
        guard let current = Self.usbDevices(reusing: before ?? [:]) else { return [] }
        previous = current
        guard let before else { return [] }

        let disconnected = before.filter { current[$0.key] == nil }.values.sorted()
        let connected = current.filter { before[$0.key] == nil }.values.sorted()
        return disconnected.map { .init(name: $0, connected: false) }
            + connected.map { .init(name: $0, connected: true) }
    }

    private static func usbDevices(reusing known: [UInt64: String]) -> [UInt64: String]? {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        guard iterator != 0 else { return [:] }
        defer { IOObjectRelease(iterator) }

        var result: [UInt64: String] = [:]
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return nil }
            result[id] = known[id] ?? productName(of: service)
        }
        // A registry change during enumeration can invalidate a partial snapshot.
        return IOIteratorIsValid(iterator) != 0 ? result : nil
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
