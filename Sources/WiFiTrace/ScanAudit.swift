import Foundation
import Observation

/// Session-only, opt-in. The app never asks for elevated rights. Work cannot
/// cross a pause, change of privacy settings, sleep or clear-history boundary.
@MainActor @Observable
final class ScanAudit {
    var enabled = false { didSet { reset() } }
    private(set) var status = "Off"
    @ObservationIgnored private var since = Date()
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var due: Date?
    @ObservationIgnored private var pending: [ProcessEvent]?
    @ObservationIgnored private var matcher = RequestMatcher()
    @ObservationIgnored private var query: Task<Void, Never>?
    @ObservationIgnored private var failed = false
    @ObservationIgnored private var previousSlow: Date?

    func reset() {
        query?.cancel()
        query = nil
        since = Date()
        pending = nil
        lastAttempt = nil
        previousSlow = nil
        due = nil
        failed = false
        matcher = RequestMatcher()
        status = enabled ? "Waiting for a router stall" : "Off"
    }

    func capture(_ starts: [ProcessStart]?, sample: Sample) -> [ProcessEvent]? {
        guard enabled, !failed else { return nil }
        let now = sample.time
        matcher.record(starts ?? [], now: now)
        let consecutive = previousSlow.map { (0...5.5).contains(now.timeIntervalSince($0)) } ?? false
        previousSlow = sample.usableProbe && sample.slowProbe ? now : nil
        if previousSlow != nil && (consecutive || sample.probe == .timeout || (sample.latency ?? 0) >= 500) {
            // Wait for the burst to finish. A subsequent overlap is deduplicated.
            if due == nil { due = now.addingTimeInterval(12) }
        }
        if let due, now >= due, query == nil,
           lastAttempt.map({ now.timeIntervalSince($0) >= 60 }) ?? true {
            self.due = nil
            lastAttempt = now
            status = "Checking scan requesters…"
            query = Task { [weak self] in
                do {
                    let entries = try await ScanLog.recent()
                    guard let self, !Task.isCancelled else { return }
                    let matched = matcher.resolve(entries.requests, since: since, now: Date())
                    pending = matched
                    status = matched.isEmpty ? "No new readable requests in the last check" :
                        "\(matched.count) new scan request" + (matched.count == 1 ? "" : "s") + " in the last check"
                    if entries.unreadable > 0 {
                        status += " · \(entries.unreadable) hidden or unrecognized"
                    }
                    query = nil
                } catch {
                    guard let self, !Task.isCancelled else { return }
                    status = (error as? ScanLog.Failure)?.errorDescription ?? "Scan request log unavailable."
                    failed = true
                    matcher = RequestMatcher()
                    query = nil
                }
            }
        }
        defer { pending = nil }
        return pending
    }
}
