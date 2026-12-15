import Foundation
import XCTest
@testable import WiFiTrace

final class ConnectionTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func sample(_ second: Int, _ gateway: GatewayReading = .reply(5), signal: Int? = -60,
                        noise: Int? = -92, channel: Int = 44, state: Radio.State = .connected) -> Sample {
        Sample(time: start.addingTimeInterval(Double(second)),
               radio: Radio(state: state, noise: noise, signal: signal, channel: channel, band: "5 GHz"),
               displays: nil, gateway: gateway)
    }

    private func report(_ rows: [Sample]) -> RangeReport {
        RangeReport(Timeline(rows, end: rows.last?.time ?? start))
    }

    @MainActor
    func testOpeningDashboardDefaultsToAllGraphsAndHonorsExplicitDestinations() {
        let monitor = Monitor()
        XCTAssertEqual(monitor.module, .all)
        monitor.show(.overview)
        monitor.investigation = .apps
        monitor.openDashboard()
        XCTAssertNil(monitor.investigation)
        XCTAssertEqual(monitor.module, .all)
        monitor.openFromPanel(.traffic, pane: nil)
        XCTAssertEqual(monitor.module, .traffic)
        monitor.openFromPanel(.all, pane: .timings)
        XCTAssertEqual(monitor.investigation, .timings)
        monitor.openFromPanel(.all, pane: nil)
        XCTAssertNil(monitor.investigation)
        XCTAssertEqual(monitor.module, .all)
    }

    func testAppReadingsUsePairedRadioValuesAndSeparateRouterTimeouts() throws {
        var rows = [sample(-8, .timeout), sample(-6), sample(-4, noise: 0), sample(-2, signal: nil),
                    sample(0, .timeout, noise: -80), sample(2, .disabled, noise: -80),
                    sample(4, .reply(34), noise: -82), sample(6, .unavailable, noise: -82), sample(8, .timeout)]
        let worker = ProcessEvent(time: start, name: "Helper", parent: "Reader")
        let next = ProcessEvent(time: rows[5].time, name: "Helper", parent: "Reader")
        rows[5].activity = Activity(events: [], workload: nil, power: nil,
                                    evidence: ProcessEvidence(starts: [worker, worker, next]))
        let report = Analysis(rows)
        let app = try XCTUnwrap(report.apps.first { $0.id == "Reader" })
        XCTAssertEqual(app.moments.map(\.time), [next.time, worker.time])
        let data = AppMeasurements(report.rows, at: worker.time)
        XCTAssertNil(data.limitation)
        XCTAssertEqual(data.before.measurement(.noise).median, -92)
        XCTAssertEqual(data.before.measurement(.signal).median, -60)
        XCTAssertEqual(data.before.measurement(.clarity).count, 1)
        XCTAssertNil(data.before.measurement(.clarity).median)
        XCTAssertEqual(data.after.measurement(.noise).median, -81)
        XCTAssertEqual(data.after.measurement(.clarity).median, 21)
        XCTAssertEqual(data.before.readings.summary.timeoutCount, 0)
        XCTAssertEqual(data.after.readings.summary.timeoutCount, 1)
        XCTAssertEqual(data.after.readings.summary.attempts, 2)
        XCTAssertEqual(data.after.peak, 34)
    }

    func testAppComparisonStopsAtGapsOrLinkChanges() {
        var rows = stride(from: -6, through: 8, by: 2).map { sample($0) }
        XCTAssertNotNil(AppMeasurements(rows.filter { ![-2, 0].contains(Int($0.time.timeIntervalSince(start))) },
                                        at: start).limitation)
        rows[4] = sample(2, channel: 48)
        XCTAssertNotNil(AppMeasurements(rows, at: start).limitation)
        rows[4] = sample(2)
        rows[7].activity = Activity(events: [], workload: nil, power: nil,
                                    evidence: ProcessEvidence(handoffs: [start.addingTimeInterval(7)]))
        XCTAssertNotNil(AppMeasurements(rows, at: start).limitation)
    }

    func testSignalNoiseAndClarityHaveDifferentDirections() {
        let good = ConnectionCheck([sample(0), sample(2), sample(4, signal: -67)])
        XCTAssertEqual(good.state, .good)
        XCTAssertEqual(good.readings.map(\.label), ["Strong", "Quiet", "Clear"])
        XCTAssertEqual(good.clarity.number, "25 dB")
        let noisy = ConnectionCheck([sample(0, noise: -79)])
        XCTAssertEqual(noisy.state, .noisy)
        XCTAssertEqual(noisy.signal.label, "Strong")
        XCTAssertEqual(noisy.noise.label, "High")
        XCTAssertEqual(noisy.clarity.value, 19)
        XCTAssertEqual(ConnectionCheck([sample(0, signal: -75)]).state, .weak)
        XCTAssertEqual(ConnectionCheck([sample(0, signal: -69, noise: -89)]).clarity.label, "Fair")
        // A high noise floor can still leave plenty of headroom.
        XCTAssertEqual(ConnectionCheck([sample(0), sample(2), sample(4, signal: -42, noise: -75)]).state, .good)
    }

    func testReadingColorsAtCutoffsAndWhenDataIsMissing() {
        typealias Tone = RadioReading.Tone
        let boundaries: [(TraceKind, [Double], [Tone])] = [
            (.noise, [-90, -89.5, -81, -80], [.good, .caution, .caution, .problem]),
            (.signal, [-75, -74.5, -68, -67], [.problem, .caution, .caution, .good]),
            (.clarity, [19, 20, 24.5, 25], [.problem, .caution, .caution, .good]),
            (.router, [49, 50, 100, 199, 200], [.good, .caution, .caution, .caution, .problem])
        ]
        for (kind, values, tones) in boundaries {
            XCTAssertEqual(values.compactMap { kind.grade($0)?.tone }, tones, kind.title)
            XCTAssertNil(kind.grade(for: nil))
        }
        let noisy = sample(0, .timeout, signal: -42, noise: -75)
        XCTAssertEqual(TraceKind.noise.grade(for: noisy)?.tone, .problem)
        XCTAssertEqual(TraceKind.clarity.grade(for: noisy)?.tone, .good)
        XCTAssertEqual(TraceKind.router.grade(for: noisy)?.tone, .problem)
        let partial = sample(1, .unavailable, noise: 0)
        for kind in [TraceKind.noise, .clarity, .router] {
            XCTAssertNil(kind.grade(for: partial))
        }
        XCTAssertNil(TraceKind.router.grade(for: sample(2, .disabled)))
        XCTAssertNil(TraceKind.noise.grade(0))
        XCTAssertEqual(TraceKind.clarity.grade(0)?.tone, .problem)
        for boundary in [50.0, 100, 200] {
            XCTAssertNotEqual(Sample.ms(boundary - 0.02), Sample.ms(boundary))
        }
        XCTAssertEqual(Sample.ms(73.6, summary: true), (73.6).formatted())
        XCTAssertNil(TraceKind.upload.grade(1_500_000))
        XCTAssertEqual(ConnectionCheck([sample(3, signal: -66, noise: -84)]).state, .lowClarity)
    }

    func testAggregateTrafficCanBeGraphedWithoutRecordingNames() throws {
        let load = Workload(cpuName: "Private Process", cpuPercent: 91, otherBusyProcesses: nil,
                            receivedPerSecond: 41234, sentPerSecond: 56789)
        var point = sample(0)
        point.traffic = Sample.Traffic(load)
        let data = try JSONEncoder().encode(point)
        let restored = try JSONDecoder().decode(Sample.self, from: data)
        XCTAssertEqual(TraceKind.download.value(restored), 41234)
        XCTAssertEqual(TraceKind.upload.value(restored), 56789)
        XCTAssertNil(TraceKind.topCPU.value(restored))
        XCTAssertFalse(Analysis([restored]).hasActivity)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Private Process"))
        XCTAssertFalse(History.csv([restored]).contains("41234"))
        var older = sample(2)
        older.activity = Activity(events: [], workload: load, power: nil)
        XCTAssertEqual(TraceKind.download.value(older), 41234)
        XCTAssertEqual(TraceKind.topCPU.value(older), 91)
    }

    func testClickSelectsTheSpikeWithinADenseGraphColumnAndKeepsGapsEmpty() {
        let rows = [sample(-45, noise: -60), sample(-25, .timeout), sample(0), sample(30, .reply(480))]
        let graph = Timeline(rows, end: start.addingTimeInterval(350), span: 86400, fixedRange: true)
        XCTAssertEqual(graph.inspectTime(near: start, secondsPerPoint: 120, heightFraction: 1, kind: .noise),
                       rows[0].time)
        XCTAssertEqual(graph.inspectTime(near: start, secondsPerPoint: 120, heightFraction: 1, kind: .router),
                       rows[1].time)
        XCTAssertEqual(graph.inspectTime(near: start, secondsPerPoint: 120, heightFraction: 0.96, kind: .router),
                       rows[3].time)
        let gap = start.addingTimeInterval(300)
        XCTAssertEqual(graph.inspectTime(near: gap, secondsPerPoint: 120, heightFraction: 1, kind: .router), gap)
        XCTAssertNil(graph.nearest(to: gap))
    }

    func testMissingAndUnpairedReadingsStayUnknown() throws {
        var rows = [sample(-18, noise: nil), sample(-16, signal: nil), sample(-14, noise: 0)]
        let check = ConnectionCheck(rows)
        XCTAssertEqual(check.state, .limited)
        XCTAssertNil(check.clarity.value)
        XCTAssertEqual(check.noise.tone, .unknown)
        rows.append(sample(0))
        rows[3].marked = true
        rows.append(sample(12, signal: -55, noise: -91))
        let compare = try XCTUnwrap(ChangeComparison(rows, selected: nil, minutes: 1))
        XCTAssertNil(compare.before.medianClarity)
        XCTAssertEqual(compare.before.clarityCount, 0)
        XCTAssertEqual(compare.after.medianClarity, 36)
        XCTAssertFalse(report(rows).findings.contains { $0.title.contains("Low clarity") })
        XCTAssertEqual(ConnectionCheck([sample(1, .unavailable, state: .off)]).state, .off)
        XCTAssertNil(ConnectionCheck([sample(1, .unavailable, state: .off)]).signal.value)
    }

    func testHistoricalAndUnansweredChecksNeverPromiseLiveResults() {
        let partial = [sample(0), sample(2)]
        XCTAssertEqual(ConnectionCheck(partial).state, .waiting)
        XCTAssertEqual(ConnectionCheck(partial, live: false).title, "Too few recorded checks")
        XCTAssertEqual(ConnectionCheck([], live: false).title, "No readings in this range")
        XCTAssertEqual(ConnectionCheck([sample(0, .disabled)], live: false).title, "Router checks were off")
        XCTAssertEqual(ConnectionCheck([sample(0, .unavailable)]).state, .noRoute)
        let misses = [0, 2, 4].map { sample($0, .timeout) }
        XCTAssertEqual(ConnectionCheck(misses).state, .noReplies)
        let result = report(misses + [sample(6, .disabled), sample(8, .unavailable)])
        XCTAssertEqual(result.checks, 3)
        XCTAssertEqual(result.misses, 3)
        XCTAssertNil(result.median)
    }

    func testRecentAssessmentIsScopedToContinuousProbesOnOneLink() {
        let earlier = [sample(0, .timeout), sample(2), sample(4)]
        XCTAssertEqual(ConnectionCheck(earlier).state, .delay)
        XCTAssertEqual(ConnectionCheck(earlier + [sample(6, channel: 48)]).state, .waiting)
        XCTAssertEqual(ConnectionCheck(earlier + [sample(12)]).state, .waiting)
        XCTAssertEqual(ConnectionCheck(earlier + [sample(6, .disabled), sample(8)]).state, .waiting)
        var moved = sample(6)
        moved.activity = Activity(events: [], workload: nil, power: nil,
                                  evidence: ProcessEvidence(starts: [], updates: [], handoffs: [moved.time]))
        XCTAssertEqual(ConnectionCheck(earlier + [moved]).state, .waiting)
        let recovered = earlier + stride(from: 6, through: 62, by: 2).map { sample($0) }
        XCTAssertEqual(ConnectionCheck(recovered).state, .good)
        XCTAssertEqual(report(recovered).misses, 1)
    }

    func testSustainedDelaysSurviveRecoveryButNeverSpanGaps() {
        let elevated = [0, 2, 4].map { sample($0, .reply(150)) }
        XCTAssertEqual(ConnectionCheck(elevated).state, .highDelay)
        let recovered = elevated + [sample(6)]
        XCTAssertEqual(ConnectionCheck(recovered).state, .good)
        XCTAssertTrue(report(recovered).findings.contains { $0.title.contains("100 ms") })
        let split = Array(elevated.prefix(2)) + [sample(10, .reply(150))]
        XCTAssertFalse(report(split).findings.contains { $0.title.contains("100 ms") })
        XCTAssertEqual(report(split).gaps, 1)
    }

    func testSummaryContainsMeasurementsWithoutLocalActivityOrNames() {
        var event = sample(2, .timeout)
        event.activity = Activity(events: [.init(time: event.time, kind: .usbDisconnected, name: "Private Dock")],
                                  workload: nil, power: "Private Power",
                                  evidence: ProcessEvidence(starts: [.init(time: event.time, name: "Private App",
                                                                          parent: "Private Service")],
                                                            updates: [], handoffs: []))
        let rows = [sample(0), event, sample(4, .reply(300))]
        let trace = Timeline(rows, end: rows.last!.time)
        let result = RangeReport(trace)
        let summary = result.text(for: trace)
        XCTAssertEqual(result.median, 152.5)
        XCTAssertEqual(result.slow, 1)
        XCTAssertTrue(summary.contains("1 of 3 timed out"))
        XCTAssertTrue(summary.contains("32 dB"))
        XCTAssertFalse(summary.contains("Private"))
    }
}
