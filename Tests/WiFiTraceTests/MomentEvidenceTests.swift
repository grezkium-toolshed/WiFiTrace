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
