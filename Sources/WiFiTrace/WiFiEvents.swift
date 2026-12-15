import CoreWLAN
import Foundation

/// One cache update means new results, not necessarily a separate scan. Keep
/// timestamps only. The interface name is used in memory to select the radio.
final class WiFiEvents: NSObject, CWEventDelegate, @unchecked Sendable {
    struct Batch: Sendable {
        var updates: [Date]?
        var handoffs: [Date]?
    }

    private struct Note {
        let interface: String
        let date: Date
        let scan: Bool
    }

    // CoreWLAN calls back on its own queue. Lock only the small mailbox, never an API call.
    private let lock = NSLock()
    private var notes = [Note]()
    private var invalid = false

    func scanCacheUpdatedForWiFiInterface(withName name: String) {
        append(name, scan: true)
    }

    func bssidDidChangeForWiFiInterface(withName name: String) {
        append(name, scan: false)
    }

    private func append(_ name: String, scan: Bool) {
        lock.withLock {
            if notes.count < 128 {
                notes.append(Note(interface: name, date: Date(), scan: scan))
            } else {
                invalid = true
            }
        }
    }

    func clientConnectionInterrupted() { lock.withLock { invalid = true } }
    func clientConnectionInvalidated() { lock.withLock { invalid = true } }

    func take(for interface: String?, through time: Date) -> Batch? {
        lock.withLock {
            guard !invalid else { return nil }
            let recent = notes.filter {
                $0.date <= time && time.timeIntervalSince($0.date) < 6 && $0.interface == interface
            }
            notes.removeAll { $0.date <= time }
            guard interface != nil else { return Batch() }
            return Batch(updates: recent.filter(\.scan).map(\.date),
                         handoffs: recent.filter { !$0.scan }.map(\.date))
        }
    }
}
