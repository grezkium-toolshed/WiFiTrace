import Foundation
import XCTest
@testable import WiFiTrace

final class PatternTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func samples(through end: Int, timeouts: Set<Int> = [], delays: Set<Int> = [],
                         gap: Range<Int>? = nil, includeEvidence: Bool = false) -> [Sample] {
        stride(from: 0, through: end, by: 2).compactMap { second -> Sample? in
            if gap?.contains(second) == true { return nil }
            let time = start.addingTimeInterval(Double(second))
            let gateway: GatewayReading = timeouts.contains(second) ? .timeout : .reply(delays.contains(second) ? 550 : 5)
            var row = Sample(time: time, radio: Radio(state: .connected, channel: 44, band: "5 GHz"),
                             displays: nil, gateway: gateway)
            if includeEvidence {
                row.activity = Activity(events: [], workload: nil, power: nil,
                    evidence: ProcessEvidence(starts: [], updates: [], handoffs: []))
            }
            return row
        }
    }

    func testAdaptsToSamplingJitterAndSkipsMissingWindows() throws {
        let times = Set((1...20).map { $0 * 300 + ($0 % 3 == 0 ? 2 : 0) } + [1_050])
        let rows = samples(through: 6_030, timeouts: times, gap: 2_500..<3_100)
        let rhythm = try XCTUnwrap(Analysis(rows).pattern?.rhythm)
        XCTAssertEqual(rhythm.period, 300, accuracy: 0.3)
        XCTAssertTrue(rhythm.supported)
        XCTAssertEqual(rhythm.expected, .init(hits: 15, measured: 15, gaps: 2))
        XCTAssertEqual(rhythm.between.hits, 1)
        XCTAssertEqual(rhythm.next?.timeIntervalSince(start) ?? 0, 6_300, accuracy: 3)
    }

    func testSlowRepliesAloneAndIsolatedExtraStalls() throws {
        let rows = samples(through: 395, delays: [60, 120, 144, 180, 240, 300, 360])
        let rhythm = try XCTUnwrap(PatternReport.find(in: rows)?.rhythm)
        XCTAssertFalse(rhythm.timeoutsOnly)
        XCTAssertTrue(rhythm.supported)
        XCTAssertEqual(rhythm.period, 60)
        XCTAssertEqual(rhythm.count, 6)
        XCTAssertNil(PatternReport.find(in: Array(rows.prefix(70))))
    }

    func testStopsPredictingAfterMeasuredQuietAndRejectsIsolatedTriples() throws {
        let stopped = samples(through: 530, timeouts: [60, 120, 180, 240, 300, 360])
        let rhythm = try XCTUnwrap(PatternReport.find(in: stopped)?.rhythm)
        XCTAssertNil(rhythm.next)
        XCTAssertEqual(rhythm.expected.measured, 5)
        let accidental = samples(through: 400, timeouts: [60, 120, 180])
        XCTAssertNil(PatternReport.find(in: accidental))
    }

    func testDistinctStartsAndBalancedControlsSeparateAHelperFromBackgroundWork() throws {
        var rows = samples(through: 400, timeouts: [60, 120, 180, 240, 300, 360], includeEvidence: true)
        for i in rows.indices where i > 0 && i.isMultiple(of: 15) {
            let time = rows[i].time
            let common = ProcessEvent(time: time, name: "Background")
            let helper = ProcessEvent(time: time.addingTimeInterval(-1), name: "Worker", parent: "Inventory")
            let later = ProcessEvent(time: time.addingTimeInterval(1), name: "Late")
            var history = [common]
            if i.isMultiple(of: 30) {
                history += [helper, helper]
                rows[i+1].activity?.evidence?.starts = [later]
                rows[i+1].activity?.evidence?.updates = [time, time.addingTimeInterval(1)]
                rows[i+10].activity?.evidence?.requests = [helper]
            }
            rows[i].activity?.evidence?.starts = history
        }
        let analysis = Analysis(rows)
        let report = try XCTUnwrap(analysis.pattern)
        XCTAssertTrue(analysis.processStarts.contains { $0.name == "Late" })
        let incident = try XCTUnwrap(analysis.incidents.first)
        XCTAssertTrue(incident.launches.contains { $0.label == "Inventory → Worker" })
        XCTAssertFalse(incident.launches.contains { $0.name == "Late" })
        XCTAssertEqual(report.candidates.map(\.label), ["Inventory → Worker"])
        XCTAssertEqual(report.candidates.first?.matches, 6)
        XCTAssertEqual(report.resultUpdates.hits, 6, "Multiple updates from a scan count as one window")
        XCTAssertEqual(report.requesters.first?.matches, 6)
        XCTAssertEqual(report.processPairs, 6)
        XCTAssertFalse(report.summary().contains("Inventory"))
        XCTAssertTrue(report.summary(includeNames: true).contains("Inventory"))
        let csv = History.csv(rows)
        XCTAssertFalse(csv.contains("Worker"))
        XCTAssertFalse(csv.contains("Inventory"))
    }

    func testRanksCooccurringStartsByOrderOfFirstResultsUpdate() throws {
        var rows = samples(through: 400, timeouts: [60, 120, 180, 240, 300, 360], includeEvidence: true)
        for i in stride(from: 30, through: 180, by: 30) {
            let onset = rows[i].time
            let update = onset.addingTimeInterval(-1)
            let early = ProcessEvent(time: onset.addingTimeInterval(-1.5), name: "Worker")
            let repeatStart = ProcessEvent(time: onset, name: "Worker")
            let other = ProcessEvent(time: i == 120 ? update : onset, name: "Observer")
            rows[i].activity?.evidence?.starts = [repeatStart, early, early, other]
            // One window lacks full coverage and one has no update.
            if i == 150 { rows[i].activity?.evidence?.updates = nil }
            if i != 180 {
                rows[i+1].activity?.evidence?.updates = [onset.addingTimeInterval(1), update, update]
            }
        }
        let report = try XCTUnwrap(PatternReport.find(in: rows))
        XCTAssertEqual(report.candidates.map(\.label), ["Worker", "Observer"])
        let worker = try XCTUnwrap(report.candidates.first)
        XCTAssertEqual(worker.updateWindows, 5)
        XCTAssertEqual(worker.withUpdates, 4)
        let detail = try XCTUnwrap(worker.orderDetail)
        XCTAssertTrue(detail.contains("4 of 4"))
        XCTAssertTrue(try XCTUnwrap(report.candidates.last?.orderDetail).contains("0 of 4"))
        XCTAssertTrue(report.summary().contains(detail))
        XCTAssertFalse(report.summary().contains("Worker"))
    }

    func testFrequentHelperIsAlsoComparedAgainstItsOwnQuietRuns() throws {
        var rows = samples(through: 1_830, timeouts: [300, 600, 900, 1200, 1500, 1800], includeEvidence: true)
        for i in rows.indices where i > 0 && i.isMultiple(of: 30) {
            let time = rows[i].time
            let launch = ProcessEvent(time: time.addingTimeInterval(-1), name: "Reader", parent: "Inventory")
            rows[i].activity?.evidence?.starts = [launch, launch]
            rows[i+1].activity?.evidence?.starts = [ProcessEvent(time: time.addingTimeInterval(1), name: "Reader", parent: "Inventory")]
            if i.isMultiple(of: 150) || i == 30 {
                rows[i+1].activity?.evidence?.updates = [time.addingTimeInterval(1)]
            }
        }
        let analysis = Analysis(rows)
        let schedule = try XCTUnwrap(analysis.apps.first(where: { $0.id == "Inventory" })?.routine)
        XCTAssertEqual(schedule.rhythm.period, 60, accuracy: 0.1)
        XCTAssertEqual(schedule.measured, 30)
        XCTAssertEqual(schedule.stalled, 6)
        let report = try XCTUnwrap(analysis.pattern)
        XCTAssertEqual(report.rhythm.period, 300, accuracy: 0.1)
        let clue = try XCTUnwrap(report.candidates.first)
        XCTAssertEqual(clue.matches, 6)
        XCTAssertEqual(clue.withUpdates, 6)
        XCTAssertEqual(clue.controls, 0)
        XCTAssertEqual(clue.quietStarts, 24)
        XCTAssertEqual(clue.quietWithUpdates, 1)
        XCTAssertFalse(report.summary().contains("Reader"))
        XCTAssertTrue(report.summary().contains("1 of 24"))
    }

    func testResultScheduleContinuesAfterStallsStopAndExcludesAMidWindowHandoff() throws {
        var rows = samples(through: 2_430, timeouts: [302, 602, 902, 1202, 1502], includeEvidence: true)
        let mode = Displays.Mode(width: 1920, height: 1080, hertz: 60)
        for i in rows.indices {
            let old = rows[i]
            let displays = Displays(builtIn: true, external: i < 800 ? [mode] : [])
            var row = Sample(time: old.time, radio: old.radio, displays: displays,
                             gateway: old.probe == .timeout ? .timeout : .reply(4))
            row.activity = old.activity
            if i > 0 && i.isMultiple(of: 150) {
                let time = row.time
                let early = ProcessEvent(time: time.addingTimeInterval(-1), name: "Reader", parent: "Service")
                row.activity?.evidence?.starts = [early, early, ProcessEvent(time: time, name: "Too late")]
                row.activity?.evidence?.updates = [time, time]
                if i == 900 { row.activity?.evidence?.handoffs = [time] }
            }
            rows[i] = row
        }
        let report = Analysis(rows)
        let schedule = try XCTUnwrap(report.updateSchedule)
        XCTAssertEqual(schedule.rhythm.period, 300, accuracy: 0.1)
        XCTAssertNil(report.pattern?.rhythm.next)
        XCTAssertNotNil(schedule.rhythm.next)
        XCTAssertEqual(schedule.external.groups, 5)
        XCTAssertEqual(schedule.external.timedOut, 5)
        XCTAssertEqual(schedule.builtIn.groups, 2)
        XCTAssertEqual(schedule.builtIn.stalled, 0)
        XCTAssertEqual(schedule.skipped, 1)
        XCTAssertEqual(schedule.launches.map(\.name), ["Reader"])
        XCTAssertEqual(schedule.launches.first?.matches, 8)
        XCTAssertFalse(schedule.summary().contains("Service"))
        XCTAssertTrue(schedule.summary(includeNames: true).contains("Service → Reader"))
    }

    @MainActor
    func testNamedHistoryCannotEnableRecordingAfterPreferenceReset() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let archive = History(directory: directory)
        var old = Sample(time: Date().addingTimeInterval(-30), radio: Radio(state: .connected),
                         displays: nil, gateway: .disabled)
        old.activity = Activity(events: [.init(time: old.time, kind: .launch, name: "Reader")],
                                workload: nil, power: nil)
        try await archive.append(old)
        let monitor = Monitor(defaults: defaults, archive: archive)
        monitor.sleep(true) // Restore without starting any live sensors.
        await monitor.start().value
        XCTAssertTrue(monitor.ready)
        XCTAssertFalse(monitor.running)
        XCTAssertEqual(monitor.snapshot().first?.activity?.events.first?.name, "Reader")
        XCTAssertFalse(monitor.recordActivity)
        XCTAssertTrue(monitor.trafficEnabled)
        monitor.recordActivity = true
        XCTAssertTrue(Monitor(defaults: defaults, archive: archive).recordActivity)
        monitor.recordActivity = false
        defaults.removeObject(forKey: "omitTraffic")
        let optedOut = Monitor(defaults: defaults, archive: archive)
        optedOut.sleep(true)
        await optedOut.start().value
        XCTAssertFalse(optedOut.recordActivity)
        XCTAssertFalse(optedOut.trafficEnabled)
        optedOut.trafficEnabled = true
        let restored = Monitor(defaults: defaults, archive: archive)
        XCTAssertTrue(restored.trafficEnabled)
        XCTAssertFalse(restored.recordActivity)
    }

    @MainActor
    func testSwitchingRecordingsWithTheSameNameClearsSourceSpecificInvestigation() async throws {
        let monitor = Monitor()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: file) }
        try History.csv(samples(through: 60, includeEvidence: true)).write(to: file, atomically: true, encoding: .utf8)
        let first = try XCTUnwrap(monitor.review(file))
        await first.value
        XCTAssertTrue(monitor.canExport)
        let source = monitor.sourceID
        monitor.investigation = .timings
        monitor.appFocus = "Reader"
        let replacement = samples(through: 20, includeEvidence: true)
        try History.csv(replacement).write(to: file, atomically: true, encoding: .utf8)
        let pending = try XCTUnwrap(monitor.review(file))
        XCTAssertTrue(monitor.loadingRecording)
        XCTAssertFalse(monitor.canExport)
        XCTAssertNil(monitor.review(file))
        await pending.value
        XCTAssertNotEqual(monitor.sourceID, source)
        XCTAssertNil(monitor.investigation)
        XCTAssertNil(monitor.appFocus)
        XCTAssertTrue(monitor.canExport)
        XCTAssertEqual(monitor.snapshot().map(\.time), replacement.map(\.time))
        XCTAssertTrue(monitor.snapshot().allSatisfy { $0.activity == nil })
        let current = monitor.sourceID
        try "damaged".write(to: file, atomically: true, encoding: .utf8)
        let invalid = try XCTUnwrap(monitor.review(file))
        await invalid.value
        XCTAssertNotNil(monitor.failure)
        XCTAssertEqual(monitor.sourceID, current)
        XCTAssertEqual(monitor.snapshot().count, replacement.count)
        monitor.dismissRecording()
        XCTAssertNotEqual(monitor.sourceID, current)
        XCTAssertTrue(monitor.snapshot().isEmpty)
    }

    func testSharedCSVAndOlderHistoryProvideNoProcessEvidence() throws {
        let rows = samples(through: 395, timeouts: [60, 120, 180, 240, 300, 360])
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: temp) }
        try History.csv(rows).write(to: temp, atomically: true, encoding: .utf8)
        let report = try XCTUnwrap(Analysis(Recording.read(temp)).pattern)
        XCTAssertTrue(report.rhythm.supported)
        XCTAssertTrue(report.candidates.isEmpty)
        XCTAssertEqual(report.resultUpdates.measured, 0)
        let previous = try JSONDecoder().decode(Activity.self, from: Data(#"{"events":[],"power":"Battery"}"#.utf8))
        XCTAssertNil(previous.evidence)
    }

    func testFirstIncidentImmediatelyShowsParentAndWorkerWithoutClaimingAScan() throws {
        var rows = samples(through: 100, timeouts: [60], includeEvidence: true)
        let onset = rows[30].time
        let worker = ProcessEvent(time: onset.addingTimeInterval(-1), name: "Reader", parent: "Service")
        let late = ProcessEvent(time: onset.addingTimeInterval(1), name: "Other")
        rows[31].activity?.evidence?.starts = [worker, worker, late]
        rows[31].activity?.evidence?.updates = [late.time, late.time]
        let report = Analysis(rows)
        XCTAssertNil(report.pattern)
        let first = try XCTUnwrap(report.apps.first)
        XCTAssertEqual(first.id, "Service")
        XCTAssertTrue(first.matches("reader", alias: nil))
        XCTAssertTrue(first.matches("Alias", alias: "Friendly alias"))
        XCTAssertEqual(first.occurrences.count, 1)
        XCTAssertEqual(first.occurrences.first?.id.time, onset)
        XCTAssertEqual(first.occurrences.first?.hasResults, true)
        XCTAssertEqual(first.occurrences.first?.logged, false)
        XCTAssertEqual(report.apps.first(where: { $0.id == "Other" })?.occurrences.count, 0)
        rows[46].activity?.evidence?.requests = [worker]
        XCTAssertTrue(try XCTUnwrap(Analysis(rows).apps.first?.occurrences.first).logged)
    }

    func testProcessTimingWithMissingActivityOrNoRouterDoesNotInventQuietChecks() throws {
        var rows = samples(through: 500, includeEvidence: true)
        for i in rows.indices {
            rows[i].probe = .disabled
            rows[i].latency = nil
            if i > 0 && i.isMultiple(of: 30) {
                let time = rows[i].time
                rows[i].activity?.evidence?.starts = [ProcessEvent(time: time, name: "Routine")]
            }
        }
        let timing = try XCTUnwrap(Analysis(rows).apps.first?.routine)
        XCTAssertEqual(timing.rhythm.period, 60, accuracy: 0.1)
        XCTAssertEqual(timing.measured, 0)
        for i in rows.indices where !i.isMultiple(of: 30) {
            rows[i].activity?.evidence?.starts = nil
        }
        XCTAssertNil(Analysis(rows).apps.first?.routine)
    }

    @MainActor
    func testFlagsSurviveReopeningAndRollOffWithHistory() throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let flags = InvestigationFlags(defaults: defaults)
        let time = Date(timeIntervalSinceReferenceDate: 700_000_000.123456)
        flags.rename("Service", to: " Example ")
        flags.toggle(app: "Service")
        flags.toggle(moment: time)
        let reopened = InvestigationFlags(defaults: defaults)
        XCTAssertEqual(reopened.apps, ["Service"])
        XCTAssertEqual(reopened.names["Service"], "Example")
        XCTAssertEqual(reopened.moments, [time])
        reopened.prune(before: time.addingTimeInterval(1))
        XCTAssertTrue(reopened.moments.isEmpty)
        reopened.clear()
        let cleared = InvestigationFlags(defaults: defaults)
        XCTAssertTrue(cleared.names.isEmpty && cleared.apps.isEmpty && cleared.moments.isEmpty)
    }

    @MainActor
    func testQuickViewPreservesTimeoutsAndMissingIntervals() {
        var rows = samples(through: 40, timeouts: [4, 40], delays: [2, 14], gap: 20..<30)
        rows[0].probe = .unavailable
        let history = ReplyHistory(rows: rows, start: start, end: start.addingTimeInterval(40), count: 4)
        XCTAssertEqual(history.columns, [.timeout, .slow, .unknown, .timeout])
        var mixed = samples(through: 6)
        mixed[1].latency = 70
        mixed[3].latency = 200
        let colors = ReplyHistory(rows: mixed, start: start, end: start.addingTimeInterval(10), count: 2)
        XCTAssertEqual(colors.columns, [.elevated, .slow])
        let partial = Timeline(Array(rows.suffix(3)), end: start.addingTimeInterval(40), fixedRange: true)
        XCTAssertEqual(partial.duration, 300)
        XCTAssertEqual(TraceKind.signal.reading(rows.last).number, "—")
        XCTAssertEqual(TraceKind.router.reading(rows.last).number, "Timeout")
    }

    func testPIDMatchingRequiresRecentSameNameAndDeduplicatesOverlappingQueries() {
        var matcher = RequestMatcher()
        let age = start.addingTimeInterval(30)
        let launches = [
            ProcessStart(time: age, pid: 40, name: "Worker", parent: "Caller"),
            ProcessStart(time: start, pid: 41, name: "Worker", parent: "Old"),
            ProcessStart(time: age, pid: 42, name: "Unrelated", parent: "Other")
        ]
        matcher.record(launches, now: age)
        let events = (40...42).map {
            ScanRequest(time: age.addingTimeInterval(Double($0 - 39)), pid: Int32($0), name: "Worker")
        }
        let now = age.addingTimeInterval(5)
        let matches = matcher.resolve(events, since: start, now: now)
        XCTAssertEqual(matches.map(\.parent), ["Caller", nil, nil])
        XCTAssertTrue(matcher.resolve(events, since: start, now: now).isEmpty)
    }
}
