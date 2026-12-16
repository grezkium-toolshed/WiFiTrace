import Foundation
import Observation

/// Owns consent and discovery. Only the explicit install action starts Sparkle.
@MainActor @Observable
final class SoftwareUpdates {
    typealias Fetch = @Sendable () async throws -> GitHubRelease
    private enum Key {
        static let daily = "checkGitHubDaily"
        static let attempted = "lastUpdateAttempt"
        static let checked = "lastUpdateCheck"
        static let version = "latestPublicVersion"
        static let installer = "latestPublicInstaller"
        static let skipped = "skippedUpdateVersion"
    }

    let current: ReleaseVersion?
    private(set) var daily: Bool
    private(set) var asking = false
    private(set) var checking = false
    private(set) var lastChecked: Date?
    private(set) var latest: GitHubRelease?
    private(set) var failure: String?
    private var skipped: ReleaseVersion?
    var available: GitHubRelease? {
        guard let current, let latest, latest.version > current else { return nil }
        return latest
    }

    // Skipping suppresses prompts, while a manual check can still offer it.
    var reminder: GitHubRelease? {
        guard let available, available.version != skipped else { return nil }
        return available
    }

    func skip(_ version: ReleaseVersion) {
        skipped = version
        defaults.set(version.description, forKey: Key.skipped)
        statusChanged()
    }

    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored var statusChanged: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var background = false
    @ObservationIgnored private var started = false

    init(version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         fetch: @escaping Fetch = GitHubRelease.latest) {
        current = ReleaseVersion(version)
        self.defaults = defaults
        self.fetch = fetch
        self.now = now
        daily = defaults.bool(forKey: Key.daily)
        skipped = ReleaseVersion(defaults.string(forKey: Key.skipped) ?? "")
        lastChecked = defaults.object(forKey: Key.checked) as? Date
        if let version = ReleaseVersion(defaults.string(forKey: Key.version) ?? "") {
            latest = GitHubRelease(version: version, hasInstaller: defaults.bool(forKey: Key.installer))
        }
    }

    func start() {
        guard !started, current != nil else { return }
        started = true
        if defaults.object(forKey: Key.daily) == nil {
            // Closing the app without answering keeps checks manual on future launches.
            defaults.set(false, forKey: Key.daily)
            asking = true
        }
        schedule()
    }

    func setDaily(_ enabled: Bool) {
        asking = false
        daily = enabled
        defaults.set(enabled, forKey: Key.daily)
        if !enabled && background {
            request?.cancel()
            request = nil
            checking = false
            background = false
        }
        schedule()
    }

    private func schedule() {
        timer?.cancel()
        timer = nil
        guard daily, current != nil, !checking else { return }
        let day: TimeInterval = 24 * 60 * 60
        let last = defaults.object(forKey: Key.attempted) as? Date ?? .distantPast
        let elapsed = now().timeIntervalSince(last)
        if (0..<day).contains(elapsed) {
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(day - elapsed)) } catch { return }
                self?.schedule()
            }
        } else {
            check(manual: false)
        }
    }

    func checkNow() {
        // The update window has its own daily toggle. A manual check settles
        // the first-run prompt without changing anyone’s saved preference.
        asking = false
        showWindow()
        check(manual: true)
    }

    /// A manual request can take over a check already in flight.
    private func check(manual: Bool) {
        guard current != nil else { return }
        if checking {
            if manual { background = false }
            return
        }
        timer?.cancel()
        defaults.set(now(), forKey: Key.attempted)
        checking = true
        background = !manual
        failure = nil
        request = Task { [weak self, fetch] in
            guard !Task.isCancelled else { return }
            let result: Result<GitHubRelease, Error>
            do { result = .success(try await fetch()) }
            catch { result = .failure(error) }
            guard !Task.isCancelled, let self else { return }
            switch result {
            case .success(let release):
                latest = release
                lastChecked = now()
                defaults.set(lastChecked, forKey: Key.checked)
                defaults.set(release.version.description, forKey: Key.version)
                defaults.set(release.hasInstaller, forKey: Key.installer)
            case .failure(GitHubRelease.Failure.rateLimited):
                failure = "GitHub is limiting requests. Please try again later."
            case .failure:
                failure = "Couldn’t check GitHub. Check your connection and try again."
            }
            checking = false
            request = nil
            background = false
            statusChanged()
            schedule()
        }
    }
}
