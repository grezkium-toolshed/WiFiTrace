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

    private func interval(_ rows: [Sample], from: Double, to: Double, kind: TraceKind = .noise) throws -> IntervalDetails {
        let trace = Timeline(rows, end: start.addingTimeInterval(to), span: to - from, fixedRange: true)
        let span = try XCTUnwrap(GraphSelection(kind: kind, timeline: trace, from: 0, to: 1))
        return IntervalDetails(selection: span, rows: rows)
    }

    func testSelectedIntervalIsInclusiveAtItsEdgesAndAssignsSplitToAfterOnce() throws {
        let rows = stride(from: -28, through: 18, by: 2).map { t -> Sample in
            let check: GatewayReading
            switch t {
            case -24, 16, 0: check = .timeout
            case 2: check = .disabled
            case 4: check = .unavailable
            case 6: check = .reply(100)
            default: check = .reply(t < 0 ? 20 : 5)
            }
            return Sample(time: start.addingTimeInterval(Double(t)),
                          radio: Radio(state: .connected, noise: t < 0 ? -74 : -91, signal: -60),
                          displays: nil, gateway: check)
        }
        let details = try interval(rows, from: -22, to: 14)
        XCTAssertEqual(details.suggestedSplit(at: nil), start.addingTimeInterval(-4))
        let result = RangeComparison(details, split: .init(details.selection, at: start))
        XCTAssertEqual(result.before.summary.count, 11)
        XCTAssertEqual(result.after.summary.count, 8)
        XCTAssertEqual(result.before.summary.timeoutCount, 0)
        XCTAssertEqual(result.after.summary.timeoutCount, 1)
        XCTAssertEqual(result.after.summary.attempts, 6)
        XCTAssertEqual(result.after.slowReplies, 1)
        XCTAssertEqual(result.before.slowReplies, 0)
        XCTAssertEqual(result.readings.first { $0.kind == .router }?.afterCount, 5)
        XCTAssertEqual(result.readings.first { $0.kind == .router }?.change, "15 ms faster")
        XCTAssertEqual(result.readings.first { $0.kind == .noise }?.change, "17 dB quieter")
        XCTAssertEqual(result.readings.first { $0.kind == .clarity }?.change, "17 dB clearer")
        XCTAssertFalse(result.hasGaps)
        let trimmed = RangeComparison(details, split: .init(details.selection, at: start, skip: true))
        XCTAssertEqual(trimmed.before.summary.count, 6)
        XCTAssertEqual(trimmed.after.summary.count, 3)
        XCTAssertEqual(trimmed.after.summary.timeoutCount, 0)
        XCTAssertFalse(trimmed.hasGaps)
    }

    func testSplitRespectsSelectedTimeThenMarkersDisplaysAndLateEvents() throws {
        var rows = stride(from: -16, through: 20, by: 2).map { sample($0, display: $0 < 0) }
        let usb = start.addingTimeInterval(0.75)
        rows[9].activity = Activity(events: [
            .init(time: usb, kind: .usbDisconnected, name: "Dock"),
            .init(time: usb, kind: .audioDisconnected, name: "Audio")
        ], workload: nil, power: nil)
        rows[18].activity = Activity(events: [], workload: nil, power: nil,
            evidence: ProcessEvidence(starts: [], updates: [], handoffs: [start.addingTimeInterval(2)]))
        let withoutMarker = try interval(rows, from: -10, to: 12)
        XCTAssertEqual(withoutMarker.suggestedSplit(at: nil), start)
        XCTAssertEqual(withoutMarker.changes.count, 2)
        XCTAssertEqual(withoutMarker.changes.last?.id, usb)
        XCTAssertEqual(withoutMarker.changes.last?.changes.count, 2)
        XCTAssertTrue(withoutMarker.wifiChanged)
        rows[5].marked = true
        let marked = try interval(rows, from: -10, to: 12)
        XCTAssertEqual(marked.suggestedSplit(at: nil), rows[5].time)
        XCTAssertEqual(marked.suggestedSplit(at: usb), usb)
        XCTAssertEqual(marked.suggestedSplit(at: rows[0].time), rows[5].time)
    }

    func testSparseComparisonKeepsOnlyAvailableValuesAndNeverInventsAChange() throws {
        let rows = [sample(-2, gateway: .timeout), sample(0, gateway: .disabled), sample(8)]
        let details = try interval(rows, from: -2, to: 8, kind: .download)
        let result = RangeComparison(details, split: .init(details.selection, at: start, skip: true))
        XCTAssertEqual(result.split.gap, 0)
        XCTAssertTrue(result.hasGaps)
        XCTAssertEqual(result.before.medianSignal, -70)
        XCTAssertEqual(result.readings.first { $0.kind == .signal }?.change, "Too few readings")
        XCTAssertNil(result.before.summary.medianReply)
        XCTAssertEqual(result.before.summary.timeoutCount, 1)
        XCTAssertEqual(result.readings.first { $0.kind == .router }?.change, "No comparison")
        XCTAssertEqual(result.readings.first { $0.kind == .download }?.change, "No comparison")
        let edge = RangeComparison(details, split: .init(details.selection, at: .distantPast))
        XCTAssertEqual(edge.before.summary.count, 0)
        XCTAssertEqual(edge.after.summary.count, rows.count)
        XCTAssertTrue(edge.readings.allSatisfy { $0.before == nil })
    }

    func testDifferentChannelsAcrossGapWarnWithoutInventingAnEventTime() throws {
        let newLink = Sample(time: start.addingTimeInterval(10),
                             radio: Radio(state: .connected, signal: -60, channel: 36),
                             displays: nil, gateway: .reply(12))
        let details = try interval([sample(-2), sample(0), newLink], from: -2, to: 10)
        XCTAssertTrue(details.wifiChanged)
        XCTAssertTrue(details.evidence.incomplete)
        XCTAssertTrue(details.evidence.events.isEmpty)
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
