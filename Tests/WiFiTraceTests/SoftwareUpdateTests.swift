import Foundation
import XCTest
@testable import WiFiTrace

final class SoftwareUpdateTests: XCTestCase {
    private func entry(tag: String = "v1.10.0", draft: Bool = false, preview: Bool = false,
                       feedSize: Int = 200, image: String = "WiFiTrace-1.10.0.dmg",
                       state: String = "uploaded") throws -> GitHubRelease {
        try GitHubRelease.parse(Data("""
        {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(preview),"assets":[
            {"name":"appcast.xml","state":"\(state)","size":\(feedSize)},
            {"name":"\(image)","state":"uploaded","size":12345,
             "browser_download_url":"https://example.invalid/other.dmg"}]}
        """.utf8))
    }

    func testStableReleaseUsesNumericOrderAndFixedAssetLocations() throws {
        let release = try entry()
        XCTAssertGreaterThan(release.version, try XCTUnwrap(ReleaseVersion("1.9.99")))
        XCTAssertTrue(release.hasInstaller)
        let base = "https://github.com/grezkium-toolshed/WiFiTrace/releases"
        XCTAssertEqual(release.releaseNotes.absoluteString, base + "/tag/v1.10.0")
        XCTAssertEqual(release.feed.absoluteString, base + "/download/v1.10.0/appcast.xml")
        XCTAssertEqual(release.image.absoluteString, base + "/download/v1.10.0/WiFiTrace-1.10.0.dmg")
        XCTAssertFalse(try entry(feedSize: 0).hasInstaller)
        XCTAssertFalse(try entry(image: "WiFiTrace-1.9.9.dmg").hasInstaller)
        XCTAssertFalse(try entry(state: "starter").hasInstaller)
    }

    func testDraftsPreviewsAndMalformedVersionsAreRejected() {
        for tag in ["v2.0.0-beta", "2.0.0", "v2.0.0/../x", "v2.0", "v2.0.0.1",
                    "v2.00.0", "v-1.0.0", "v1.+1.0", "v999999999999999999999.0.0"] {
            XCTAssertThrowsError(try entry(tag: tag), tag)
        }
        XCTAssertThrowsError(try entry(draft: true))
        XCTAssertThrowsError(try entry(preview: true))
        XCTAssertThrowsError(try GitHubRelease.parse(Data("{}".utf8)))
    }

    @MainActor private func waitForResult(_ updates: SoftwareUpdates) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while updates.checking && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(updates.checking)
    }

    @MainActor func testConsentIsOptionalAndManualChecksNeverEnableIt() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let older = try entry(tag: "v1.4.1")
        let first = SoftwareUpdates(version: "1.5.0", defaults: defaults, fetch: { older })
        first.start()
        XCTAssertTrue(first.asking)
        XCTAssertFalse(first.daily)
        XCTAssertFalse(first.checking)
        first.setDaily(false)
        XCTAssertFalse(first.asking)
        first.checkNow()
        try await waitForResult(first)
        XCTAssertEqual(first.latest, older)
        XCTAssertNil(first.available)
        let restart = SoftwareUpdates(version: "1.5.0", defaults: defaults, fetch: { older })
        restart.start()
        XCTAssertFalse(restart.asking)
        XCTAssertFalse(restart.daily)
        XCTAssertFalse(restart.checking)
    }

    @MainActor func testManualCheckDismissesFirstRunBannerEvenWhenOffline() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = SoftwareUpdates(version: "1.5.0", defaults: defaults,
                                      fetch: { throw URLError(.notConnectedToInternet) })
        updates.start()
        XCTAssertTrue(updates.asking)
        updates.checkNow()
        XCTAssertFalse(updates.asking)
        try await waitForResult(updates)
        XCTAssertNotNil(updates.failure)
        XCTAssertFalse(updates.asking)
        XCTAssertFalse(updates.daily)
        let restart = SoftwareUpdates(version: "1.5.0", defaults: defaults,
                                      fetch: { throw URLError(.notConnectedToInternet) })
        restart.start()
        XCTAssertFalse(restart.asking)
        XCTAssertFalse(restart.checking)
        restart.setDaily(true)
        restart.checkNow()
        try await waitForResult(restart)
        XCTAssertTrue(restart.daily)
        restart.setDaily(false)
    }

    @MainActor func testDailyChecksSurviveRestartAndDoNotRepeatWithinADay() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let release = try entry()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let first = SoftwareUpdates(version: "1.5.0", defaults: defaults, now: { start }) { release }
        first.start()
        first.setDaily(true)
        XCTAssertTrue(first.checking)
        try await waitForResult(first)
        XCTAssertEqual(first.available, release)
        XCTAssertEqual(first.lastChecked, start)
        let later = SoftwareUpdates(version: "1.5.0", defaults: defaults,
                                    now: { start.addingTimeInterval(3600) }) { release }
        later.start()
        XCTAssertTrue(later.daily)
        XCTAssertEqual(later.available, release)
        XCTAssertFalse(later.checking)
        let next = SoftwareUpdates(version: "1.10.0", defaults: defaults,
                                   now: { start.addingTimeInterval(86400) }) { throw GitHubRelease.Failure.rateLimited }
        next.start()
        XCTAssertTrue(next.checking)
        try await waitForResult(next)
        XCTAssertNotNil(next.failure)
        XCTAssertEqual(next.lastChecked, start)
        XCTAssertNil(next.available)
        next.setDaily(false)
    }

    @MainActor func testSkippingHidesOnlyThisReminderAcrossRestarts() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let release = try entry()
        let first = SoftwareUpdates(version: "1.5.0", defaults: defaults, fetch: { release })
        first.checkNow()
        try await waitForResult(first)
        XCTAssertEqual(first.reminder, release)
        first.skip(release.version)
        XCTAssertNil(first.reminder)
        let newer = try entry(tag: "v1.11.0", image: "WiFiTrace-1.11.0.dmg")
        let next = SoftwareUpdates(version: "1.5.0", defaults: defaults, fetch: { newer })
        XCTAssertEqual(next.available, release)
        XCTAssertNil(next.reminder)
        next.checkNow()
        try await waitForResult(next)
        XCTAssertEqual(next.reminder, newer)
    }

    @MainActor func testDisablingDailyCancelsDiscoveryAndDiscardsLateResult() async throws {
        let suite = "WiFiTraceTest-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let release = try entry()
        let updates = SoftwareUpdates(version: "1.5.0", defaults: defaults, fetch: {
            try? await Task.sleep(for: .seconds(1))
            return release
        })
        updates.start()
        updates.setDaily(true)
        XCTAssertTrue(updates.checking)
        await Task.yield()
        updates.setDaily(false)
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertFalse(updates.daily)
        XCTAssertFalse(updates.checking)
        XCTAssertNil(updates.latest)
        XCTAssertNil(updates.lastChecked)
    }
}
