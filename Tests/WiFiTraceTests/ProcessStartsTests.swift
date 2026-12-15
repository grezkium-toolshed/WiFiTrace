import Foundation
import XCTest
@testable import WiFiTrace

final class ProcessStartsTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_000)
    private let instant = ContinuousClock.now

    func testProcessScopeKeepsSystemJobsButExcludesOtherLogins() {
        XCTAssertTrue(ProcessStartSampler.canRecord(owner: 501, effective: 501, user: 501))
        XCTAssertTrue(ProcessStartSampler.canRecord(owner: 0, effective: 0, user: 501))
        XCTAssertFalse(ProcessStartSampler.canRecord(owner: 502, effective: 502, user: 501))
        XCTAssertFalse(ProcessStartSampler.canRecord(owner: 502, effective: 0, user: 501))
        XCTAssertFalse(ProcessStartSampler.canRecord(owner: 0, effective: 502, user: 501))
    }

    func testReusedPIDCountsAsNewButExistingAndUnobservedStartsDoNot() {
        let reused = entry(30, at: 1, name: "helper")
        let unchanged = entry(31, at: -2, name: "existing")
        let previous = observation(at: 0, [entry(30, at: -3, name: "former"), unchanged])
        let current = observation(at: 2, [reused, unchanged, entry(33, at: 1.5, name: "observer"),
                                          entry(34, at: -1, name: "missed")])

        XCTAssertEqual(current.starts(since: previous, excluding: 33) { _ in nil }, [
            ProcessStart(time: reused.time, pid: reused.pid, name: "helper", parent: nil)
        ])
    }

    func testSameNameParentIsSkippedAndNewerParentPIDIsRejected() {
        let ancestor = entry(2, at: -5, name: "caller", parent: 1)
        let wrapper = entry(3, at: -2, name: "helper", parent: 2)
        let previous = observation(at: 0, [ancestor, wrapper])
        let good = entry(20, at: 1, name: "helper", parent: 3)
        let newer = entry(21, at: 1.5, name: "unrelated", parent: 1)
        let stale = entry(22, at: 1, name: "child", parent: 21)
        let current = observation(at: 2, [ancestor, wrapper, good, newer, stale])

        let starts = current.starts(since: previous, excluding: 99) { _ in nil }
        XCTAssertEqual(starts?.map(\.parent), ["caller", nil, nil])
        XCTAssertEqual(starts?.map(\.pid), [20, 22, 21])
    }

    func testCoveredEmptyIntervalAndGapAreDistinct() {
        let previous = observation(at: 0, [])
        XCTAssertEqual(observation(at: 2, []).starts(since: previous, excluding: 99) { _ in nil }, [])
        XCTAssertNil(observation(at: 7, []).starts(since: previous, excluding: 99) { _ in nil })
    }

    private func observation(at seconds: Int, _ entries: [ProcessStartSampler.Entry]) -> ProcessStartSampler.Observation {
        let began = epoch.addingTimeInterval(Double(seconds))
        return ProcessStartSampler.Observation(
            began: began,
            ended: began.addingTimeInterval(0.01),
            instant: instant.advanced(by: .seconds(seconds)),
            processes: Dictionary(uniqueKeysWithValues: entries.map { ($0.pid, $0) })
        )
    }

    private func entry(
        _ pid: Int32, at seconds: Double, name: String, parent: Int32 = 1
    ) -> ProcessStartSampler.Entry {
        ProcessStartSampler.Entry(pid: pid, time: epoch.addingTimeInterval(seconds), name: name, parentPID: parent)
    }
}
