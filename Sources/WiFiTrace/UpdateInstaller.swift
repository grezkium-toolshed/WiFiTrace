import Sparkle

/// Only a user-selected release can start an install session. Sparkle verifies
/// the signed feed and disk image with the public key in the application.
@MainActor
final class UpdateInstaller: NSObject, SPUUpdaterDelegate {
    private var selected: GitHubRelease?
    private var controller: SPUStandardUpdaterController?
    var didSkip: (ReleaseVersion) -> Void = { _ in }

    func review(_ release: GitHubRelease) {
        guard release.hasInstaller else { return }
        if controller?.updater.sessionInProgress != true { selected = release }
        if controller == nil {
            let driver = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self,
                                                     userDriverDelegate: nil)
            driver.updater.userAgentString = "WiFiTrace"
            driver.updater.automaticallyChecksForUpdates = false
            driver.updater.automaticallyDownloadsUpdates = false
            driver.startUpdater()
            controller = driver
        }
        controller?.checkForUpdates(nil)
    }

    func feedURLString(for updater: SPUUpdater) -> String? { selected?.feed.absoluteString }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip, let selected, item.displayVersionString == selected.version.description {
            didSkip(selected.version)
        }
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard updateCheck == .updates, selected != nil else { throw CancellationError() }
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard let selected, updateCheck == .updates,
              item.displayVersionString == selected.version.description, item.fileURL == selected.image else {
            throw NSError(domain: "WiFiTrace.Updates", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The update doesn’t match the selected WiFiTrace release."
            ])
        }
    }
}
