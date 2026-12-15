import Foundation
import XCTest
@testable import WiFiTrace

final class ComparisonTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func sample(_ second: Int, display: Bool = true, marked: Bool = false,
                        gateway: GatewayReading = .reply(4)) -> Sample {
        let screens = Displays(builtIn: true, external: display ? [.init(width: 1920, height: 1080, hertz: 60)] : [])
        var row = Sample(time: start.addingTimeInterval(Double(second)),
                         radio: Radio(state: .connected, noise: -90, signal: second < 0 ? -70 : -60, channel: 44),
                         displays: screens, gateway: gateway)
        row.marked = marked
        return row
    }

    func testCableSwapWithSameDisplayExcludesTransitionAndNonChecks() throws {
        let rows = stride(from: -72, through: 72, by: 2).map { second in
            if second == 0 { return sample(0, marked: true, gateway: .timeout) }
            if abs(second) < 10 { return sample(second, gateway: .timeout) }
            if second == 12 { return sample(second, gateway: .disabled) }
            if second == 14 { return sample(second, gateway: .unavailable) }
            if second == 16 { return sample(second, gateway: .timeout) }
            return sample(second)
        }
        let report = try XCTUnwrap(ChangeComparison(rows, selected: nil, minutes: 1))
        XCTAssertEqual(report.before.summary.count, 30)
        XCTAssertEqual(report.after.summary.count, 30)
        XCTAssertEqual(report.before.medianSignal, -70)
        XCTAssertEqual(report.after.medianSignal, -60)
        XCTAssertEqual(report.before.summary.timeoutCount, 0)
        XCTAssertEqual(report.after.summary.timeoutCount, 1)
        XCTAssertEqual(report.after.summary.attempts, 28)
        XCTAssertFalse(report.endedEarly)
        XCTAssertFalse(report.before.incomplete)
        XCTAssertFalse(report.after.incomplete)
        XCTAssertFalse(report.wifiChanged)
    }

    func testAnchorSelectionAndGapsDoNotInventDisplayTransitions() throws {
        let interrupted = [sample(-60, display: false), sample(-4)]
        XCTAssertNil(ChangeComparison(interrupted, selected: nil, minutes: 1))
        let rows = interrupted + [sample(-2, marked: true), sample(0, display: false)]
        let latest = try XCTUnwrap(ChangeComparison(rows, selected: nil, minutes: 1))
        XCTAssertEqual(latest.time, start)
        XCTAssertTrue(latest.anotherChange)
        let earlier = try XCTUnwrap(ChangeComparison(rows, selected: rows[2].time, minutes: 5))
        XCTAssertEqual(earlier.time, rows[2].time)
        XCTAssertTrue(earlier.endedEarly)
        XCTAssertTrue(earlier.before.incomplete)
        XCTAssertNil(earlier.after.medianSignal)
        XCTAssertEqual(earlier.after.summary.attempts, 0)
    }

    func testWarnsAboutInternalGapAndHandoffDuringSkippedTime() throws {
        var rows = stride(from: -70, through: 70, by: 2).filter { !(-42 ... -30).contains($0) }
            .map { sample($0, marked: $0 == 0) }
        let marker = try XCTUnwrap(rows.firstIndex(where: \.marked))
        rows[marker].activity = Activity(events: [], workload: nil, power: nil,
                                         evidence: ProcessEvidence(starts: [], updates: [], handoffs: [start]))
        let report = try XCTUnwrap(ChangeComparison(rows, selected: nil, minutes: 1))
        XCTAssertTrue(report.before.incomplete)
        XCTAssertFalse(report.after.incomplete)
        XCTAssertTrue(report.wifiChanged)
    }

    func testPeripheralComparisonUsesEventTimeAndKeepsSimultaneousChangesTogether() throws {
        var rows = stride(from: -72, through: 72, by: 2).map { sample($0) }
        let change = start.addingTimeInterval(-0.25)
        let attached = try XCTUnwrap(rows.firstIndex { $0.time == start })
        rows[attached].activity = Activity(events: [
            .init(time: change, kind: .usbConnected, name: "Dock"),
            .init(time: change, kind: .audioOutput, name: "HDMI audio"),
            .init(time: start, kind: .launch, name: "Browser")
        ], workload: nil, power: nil)
        // A handoff just inside the comparison was reported after its end.
        rows[rows.count - 2].activity = Activity(events: [], workload: nil, power: nil,
            evidence: ProcessEvidence(starts: [], updates: [], handoffs: [start.addingTimeInterval(69)]))
        let comparison = try XCTUnwrap(ChangeComparison(rows, selected: change, minutes: 1))
        XCTAssertEqual(comparison.time, change)
        XCTAssertEqual(comparison.anchors.count, 1)
        XCTAssertEqual(comparison.anchor.changes, ["USB connected · Dock", "Default audio output · HDMI audio"])
        XCTAssertFalse(comparison.anotherChange)
        XCTAssertTrue(comparison.wifiChanged)
        XCTAssertEqual(comparison.before.medianSignal, -70)
        XCTAssertEqual(comparison.after.medianSignal, -60)
        XCTAssertNil(ChangeComparison(rows, selected: start, minutes: 1))

        var later = sample(74, marked: true)
        later.activity = Activity(events: [.init(time: later.time, kind: .bluetoothConnected, name: "Mouse")],
                                  workload: nil, power: nil)
        rows.append(later)
        let latest = try XCTUnwrap(ChangeComparison(rows, selected: nil, minutes: 1))
        XCTAssertEqual(latest.anchor.changes, ["Marker", "Bluetooth input appeared · Mouse"])
        XCTAssertEqual(ChangeComparison(rows, selected: change, minutes: 5)?.time, change)
        XCTAssertEqual(ChangeComparison(rows, selected: change, minutes: 5)?.anotherChange, true)
        XCTAssertNil(ChangeComparison([later], selected: change, minutes: 1))
    }
}
