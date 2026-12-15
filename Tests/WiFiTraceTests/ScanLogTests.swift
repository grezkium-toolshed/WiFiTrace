import Foundation
import XCTest
@testable import WiFiTrace

final class ScanLogTests: XCTestCase {
    func testParsesScanRequestsAndIgnoresCacheQueries() throws {
        let output = Data(#"""
        {"timestamp":"1970-01-01 02:00:01.123456+0200","eventMessage":"Info: <airport[100]> SCAN request received from pid 200 (Sample Scanner (Beta)) with priority=2, qos=25 (user-initiated), frontmost=no, flags=0x20 (lowPriority=0, lowLatency=1)"}
        {"timestamp":"1970-01-01 02:00:02.123456+0200","eventMessage":"Info: <airport[100]> TRIMMED QUERY SCAN CACHE request received from pid 201 (Example Daemon)"}
        {"timestamp":"1970-01-01 02:00:03.123456+0200","eventMessage":"Info: <airport[100]> SCAN request received from pid -5 (Example Scanner) with priority=2"}
        {"timestamp":"1970-01-01 02:00:04.123456+0200","eventMessage":"Info: <airport[100]> SCAN request received from pid 203 (<private>) with priority=2"}
        {"finished":1}
        """#.utf8)

        let result = try ScanLog.parse(output)
        let requests = result.requests
        XCTAssertEqual(result.unreadable, 2)
        XCTAssertEqual(requests.count, 1)
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.pid, 200)
        XCTAssertEqual(request.name, "Sample Scanner (Beta)")
        XCTAssertEqual(request.time.timeIntervalSince1970, 1.123456, accuracy: 0.000001)
    }

    func testOnlyCompletedOutputCanReportNoMatches() throws {
        let empty = try ScanLog.parse(Data(#"{"finished":1}"#.utf8))
        XCTAssertEqual(empty.requests, [])
        XCTAssertEqual(empty.unreadable, 0)
        XCTAssertThrowsError(try ScanLog.parse(Data())) { error in
            guard case ScanLog.Failure.unexpectedFormat = error else {
                return XCTFail("Expected an incomplete log document to fail")
            }
        }
    }

    func testHiddenNamesAndBadTimestampsDoNotLookLikeAQuietLog() throws {
        let result = try ScanLog.parse(Data(#"""
        {"timestamp":"1970-01-01 02:00:01.123456+0200","eventMessage":"Info: <airport[100]> SCAN request received from pid 200 (<private>) with priority=2"}
        {"timestamp":"missing","eventMessage":"Info: <airport[100]> SCAN request received from pid 201 (Worker) with priority=2"}
        {"finished":1}
        """#.utf8))
        XCTAssertTrue(result.requests.isEmpty)
        XCTAssertEqual(result.unreadable, 2)
    }
}
