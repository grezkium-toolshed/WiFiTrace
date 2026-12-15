import Foundation
import XCTest
@testable import WiFiTrace

final class MomentEvidenceTests: XCTestCase {
    private let center = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func time(_ offset: Double) -> Date { center.addingTimeInterval(offset) }

    private func sample(_ offset: Double, _ gateway: GatewayReading = .reply(4),
                        external: Bool = false) -> Sample {
        let displays = Displays(builtIn: true, external: external ? [.init(width: 1920, height: 1080, hertz: 60)] : [])
        return Sample(time: time(offset), radio: Radio(state: .connected, channel: 44),
                      displays: displays, gateway: gateway)
    }

    func testDragInEitherDirectionClampsToTheTimeAxisWithoutSnapping() throws {
        let trace = Timeline([sample(-1), sample(1)], end: time(30), span: 60, fixedRange: true)
        let forward = try XCTUnwrap(GraphSelection(kind: .noise, timeline: trace, from: 0.49, to: 0.51))
        XCTAssertEqual(forward, GraphSelection(kind: .noise, timeline: trace, from: 0.51, to: 0.49))
        XCTAssertEqual(forward.duration, 1.2, accuracy: 0.000001)
        XCTAssertEqual(forward.center, center)
        let gap = IntervalDetails(selection: forward, rows: trace.rows)
        XCTAssertTrue(gap.trace.rows.isEmpty)
        XCTAssertTrue(gap.evidence.incomplete)
        XCTAssertNil(gap.median)
        let full = try XCTUnwrap(GraphSelection(kind: .signal, timeline: trace, from: 2, to: -1))
        XCTAssertEqual(full.window, trace.start...trace.end)
        XCTAssertNil(GraphSelection(kind: .signal, timeline: trace, from: -1, to: 0))
        XCTAssertNil(GraphSelection(kind: .signal, timeline: trace, from: 0.5, to: 0.5))
    }

    func testRangeIncludesBothEdgesAndLateEventsButKeepsTimeoutsOutOfDelayStatistics() throws {
        let trace = Timeline(end: time(40), span: 80, fixedRange: true)
        let selected = try XCTUnwrap(GraphSelection(kind: .router, timeline: trace, from: 0.75, to: 0.25))
        var late = sample(112, .timeout)
        late.activity = Activity(events: [], workload: nil, power: nil,
                                 evidence: ProcessEvidence(updates: [time(19), time(20.1)]))
        let rows = [sample(-20.1, .timeout), sample(-20, .reply(4)), sample(-3, .unavailable),
                    sample(0, .timeout), sample(5, .disabled), sample(20, .reply(250)),
                    sample(20.1, .reply(999)), late]
        let result = IntervalDetails(selection: selected, rows: rows)
        XCTAssertEqual(result.trace.start, time(-20))
        XCTAssertEqual(result.trace.end, time(20))
        XCTAssertEqual(result.trace.rows.count, 5)
        XCTAssertEqual(result.validCount, 2)
        XCTAssertEqual(result.minimum?.time, time(-20))
        XCTAssertEqual(result.maximum?.time, time(20))
        XCTAssertEqual(result.median, 127)
        XCTAssertEqual(result.focus, time(20))
        XCTAssertEqual(result.firstTimeout, center)
        XCTAssertEqual(result.trace.timeoutCount, 1)
        XCTAssertEqual(result.evidence.events.map(\.time), [center, time(19), time(20)])
        let missed = IntervalDetails(selection: selected, rows: [sample(-1, .timeout), sample(1, .timeout)])
        XCTAssertNil(missed.median)
        XCTAssertNil(missed.maximum)
        XCTAssertEqual(missed.focus, time(-1))
        XCTAssertEqual(missed.trace.timeoutCount, 2)
    }

    func testSelectedMetricDeterminesWhichReadingIsHighlighted() throws {
        let rows = [Sample(time: time(-2), radio: Radio(state: .connected, noise: -92, signal: -78),
                           displays: nil, gateway: .reply(6)),
                    Sample(time: time(2), radio: Radio(state: .connected, noise: -77, signal: -52),
                           displays: nil, gateway: .reply(30))]
        let trace = Timeline(rows, end: time(3), span: 6, fixedRange: true)
        for kind in [TraceKind.signal, .clarity, .noise, .router] {
            let range = try XCTUnwrap(GraphSelection(kind: kind, timeline: trace, from: 0, to: 1))
            let details = IntervalDetails(selection: range, rows: rows)
            XCTAssertEqual(details.focus, kind == .signal || kind == .clarity ? time(-2) : time(2))
            XCTAssertFalse(details.evidence.incomplete)
        }
    }

    func testExactBoundsAndRecordedChangesWithoutPrivateActivity() {
        var marker = sample(7.5, .timeout)
        marker.marked = true
        let rows = [sample(-7.51, .timeout, external: true), sample(-7.5), sample(-5, .disabled),
                    sample(-3, .unavailable), sample(-1), sample(1, .reply(135)), sample(3), sample(5),
                    marker, sample(7.51, .timeout)]
        let moment = MomentEvidence(rows: rows, center: center)
        XCTAssertEqual(moment.center, center)
        XCTAssertEqual(moment.start, time(-7.5))
        XCTAssertEqual(moment.end, time(7.5))
        XCTAssertEqual(moment.samples, Array(rows.dropFirst().dropLast()))
        XCTAssertFalse(moment.incomplete)
        XCTAssertEqual(moment.events.map(\.time), [time(-7.5), time(1), time(7.5), time(7.5)])
        XCTAssertEqual(moment.events.first?.symbol, "display")
        XCTAssertTrue(moment.events.contains { $0.title.contains("135 ms") })
        XCTAssertTrue(moment.events.contains { $0.title == "Router timeout" })
        XCTAssertTrue(moment.events.contains { $0.title == "Marker" })
        XCTAssertEqual(Set(moment.events.map(\.id)).count, 4)
        XCTAssertTrue(moment.events.allSatisfy { $0.app == nil })
    }

    func testOriginalTimesAndSearchableParentsSurviveDelayedCapture() {
        var early = sample(-3)
        early.activity = Activity(events: [.init(time: time(-7.51), kind: .launch, name: "Outside"),
                                           .init(time: time(-4), kind: .launch, name: "Editor")],
                                  workload: nil, power: nil)
        var later = sample(9, .timeout)
        later.activity = Activity(events: [.init(time: time(6), kind: .power, name: "Battery"),
                                           .init(time: time(5), kind: .usbConnected, name: "Dock")],
                                  workload: nil, power: "Battery", evidence: ProcessEvidence(
                                    starts: [.init(time: time(4), name: "Worker", parent: "Editor")],
                                    updates: [time(7.5), time(7.51)], handoffs: [time(7)]))
        var audit = sample(96)
        audit.activity = Activity(events: [], workload: nil, power: nil, evidence: ProcessEvidence(
            requests: [.init(time: time(6.5), name: "/bin/Worker", parent: "/bin/Editor")]))
        let moment = MomentEvidence(rows: [early, later, audit], center: center)
        XCTAssertEqual(moment.samples, [early])
        XCTAssertEqual(moment.events.map(\.time), [-4, 4, 5, 6, 6.5, 7, 7.5].map(time))
        XCTAssertEqual(moment.events.compactMap(\.app), ["Editor", "Editor", "Editor"])
        XCTAssertEqual(moment.events.map(\.title), [
            "Editor opened", "Editor → Worker started", "USB connected · Dock", "Power · Battery",
            "Editor → Worker requested a Wi-Fi scan", "Wi-Fi access point changed", "Wi-Fi results updated"
        ])
    }

    func testGapsDoNotCreateDeviceChangesOrTimeouts() {
        let rows = [sample(-7), sample(-3), sample(2.5, external: true), sample(7, external: true)]
        let moment = MomentEvidence(rows: rows, center: center)
        XCTAssertTrue(moment.incomplete)
        XCTAssertEqual(moment.samples, rows)
        XCTAssertTrue(moment.events.isEmpty)
        XCTAssertTrue(MomentEvidence(rows: [sample(-7), sample(-3), sample(1)], center: center).incomplete)
        let empty = MomentEvidence(rows: [sample(-10), sample(10, external: true)], center: center)
        XCTAssertTrue(empty.incomplete)
        XCTAssertTrue(empty.samples.isEmpty)
        XCTAssertTrue(empty.events.isEmpty)
    }

    func testPeripheralChangesAreSeparateFromAppStartsAndRetainTheNoiseStep() {
        let old = Sample(time: time(-2), radio: Radio(state: .connected, noise: -72, signal: -60),
                         displays: nil, gateway: .reply(8))
        var current = Sample(time: center, radio: Radio(state: .connected, noise: -91, signal: -60),
                             displays: nil, gateway: .reply(5))
        let changes = PeripheralSampler.diff([1: "Mouse"], [2: "Keyboard"], at: center,
                                             added: .bluetoothConnected, removed: .bluetoothDisconnected)
        current.activity = Activity(events: changes + [.init(time: center, kind: .audioOutput, name: "HDMI audio")],
                                    workload: nil, power: nil)
        let evidence = MomentEvidence(rows: [old, current], center: center)
        XCTAssertEqual(evidence.events.filter(\.isPeripheral).map(\.title),
                       ["Bluetooth input disappeared · Mouse", "Bluetooth input appeared · Keyboard",
                        "Default audio output · HDMI audio"])
        XCTAssertTrue(evidence.events.contains { $0.title.contains("19 dB quieter") })
        XCTAssertTrue(evidence.events.compactMap(\.app).isEmpty)
        XCTAssertTrue(PeripheralSampler.diff(nil, [2: "Keyboard"], at: center,
                                             added: .bluetoothConnected, removed: .bluetoothDisconnected).isEmpty)
    }
}
