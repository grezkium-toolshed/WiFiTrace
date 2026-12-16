import SwiftUI

struct UpdateMenuItems: View {
    @Environment(SoftwareUpdates.self) private var updates

    var body: some View {
        Button("Check for Updates…", action: updates.checkNow)
        Toggle("Check daily for updates", isOn: Binding(get: { updates.daily }, set: updates.setDaily))
    }
}

struct UpdateNotice: View {
    @Environment(SoftwareUpdates.self) private var updates
    var compact = false

    @ViewBuilder var body: some View {
        if updates.asking && !compact {
            HStack(spacing: 10) {
                symbol
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check GitHub for updates daily?").fontWeight(.semibold)
                    Text("Readings stay on your Mac. You choose when to install.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Manual Only") { updates.setDaily(false) }
                Button("Check Daily") { updates.setDaily(true) }.buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar).overlay(alignment: .bottom) { Divider() }
        } else if let release = updates.reminder {
            HStack(spacing: 8) {
                symbol
                Text("WiFiTrace \(release.version.description) is available").fontWeight(.medium)
                Spacer(minLength: 0)
                Button("Review…", action: updates.showWindow)
                Button { updates.skip(release.version) } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .help("Hide this version until you check manually")
                    .accessibilityLabel("Hide this update reminder")
            }
            .padding(.horizontal, compact ? 0 : 16).padding(.vertical, compact ? 0 : 8)
            .overlay(alignment: .bottom) { if !compact { Divider() } }
        }
    }

    private var symbol: some View {
        Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
    }
}

struct UpdateDetails: View {
    let updates: SoftwareUpdates
    let install: (GitHubRelease) -> Void

    private var message: (String, String, String) {
        if updates.current == nil {
            return ("hammer", "Development build", "Open the packaged WiFiTrace app to check for updates.")
        }
        if updates.checking {
            return ("", "Checking for updates…", "Looking for the latest stable release on GitHub.")
        }
        if let failure = updates.failure { return ("exclamationmark.triangle", "Check unavailable", failure) }
        guard let latest = updates.latest, let current = updates.current else {
            return ("arrow.down.circle", "Check for updates", "Find the latest stable WiFiTrace release on GitHub.")
        }
        if latest.version > current {
            return ("arrow.down.circle.fill", "WiFiTrace \(latest.version) is available",
                    latest.hasInstaller ? "Review the signed update before installing. WiFiTrace will restart."
                        : "In-app installation is unavailable for this release. See the release on GitHub.")
        }
        if latest.version < current {
            return ("checkmark.circle.fill", "You’re ahead of the public release",
                    "GitHub offers WiFiTrace \(latest.version). You already have a newer version.")
        }
        return ("checkmark.circle.fill", "You’re up to date", "WiFiTrace \(current) is the latest public release.")
    }

    var body: some View {
        let (icon, title, detail) = message
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if updates.checking { ProgressView().controlSize(.regular) }
                    else { Image(systemName: icon).font(.system(size: 32)).foregroundStyle(Color.accentColor) }
                }.frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(detail).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if let current = updates.current { Text("Installed \(current.description)") }
                        if let date = updates.lastChecked {
                            Text("·  Last checked \(date.formatted(date: .abbreviated, time: .shortened))")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Check GitHub daily for updates", isOn: Binding(get: { updates.daily }, set: updates.setDaily))
                Text("WiFiTrace sends no readings to GitHub. Installation always needs your approval.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Check Again", action: updates.checkNow)
                    .disabled(updates.checking || updates.current == nil)
                Spacer()
                if let release = updates.available, !updates.checking, updates.failure == nil {
                    Link("View Release", destination: release.releaseNotes)
                    if release.hasInstaller {
                        Button("Review & Install…") { install(release) }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(22).frame(width: 454, alignment: .leading)
    }
}
