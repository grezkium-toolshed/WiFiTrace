import AppKit
import SwiftUI

@main @MainActor
final class TraceApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let configureMenuBar = Notification.Name("WiFiTrace.configureMenuBar")
    private let monitor = Monitor()
    private let updates = SoftwareUpdates()
    private let installer = UpdateInstaller()
    private var updateWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var panel: NSPopover?
    private var didLaunch = false

    static func main() {
        let app = NSApplication.shared
        let delegate = TraceApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        monitor.quitApplication = { [weak self] in self?.quit() }
        updates.showWindow = { [weak self] in self?.showUpdates() }
        installer.didSkip = { [weak self] version in self?.updates.skip(version) }
        let view = NSHostingView(rootView: Dashboard(monitor: monitor).environment(updates))
        view.sizingOptions = []
        let frame = NSRect(x: 0, y: 0, width: 844, height: 690)
        window = NSWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "WiFiTrace"
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.contentMinSize = NSSize(width: 595, height: 610)
        window.center()
        window.setFrameAutosaveName("WiFiTraceWorkspace")
        window.delegate = self
        monitor.window = window
        // AppKit can lay out several menu bars at launch. Asking for the button
        // during placement can trigger another layout pass on the same view.
        NotificationCenter.default.addObserver(self, selector: #selector(statusBarResized),
                                               name: NSWindow.didResizeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(configureStatusButton),
                                               name: Self.configureMenuBar, object: self)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // A hidden menu bar may never post a resize. The observer is one-shot.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            NotificationCenter.default.post(name: Self.configureMenuBar, object: self)
        }
        let panel = NSPopover()
        panel.behavior = .transient
        // A pending popover animation can keep its window alive through Quit.
        panel.animates = false
        panel.contentViewController = NSHostingController(rootView: QuickPanel(monitor: monitor) { [weak self] module, pane in
            guard let self else { return }
            showWindow()
            monitor.openFromPanel(module, pane: pane)
        }.environment(updates))
        self.panel = panel
        let nc = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            nc.addObserver(self, selector: #selector(sleeping), name: event, object: nil)
        }
        for event in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(self, selector: #selector(awake), name: event, object: nil)
        }
        monitor.start()
        didLaunch = true
        openDashboard()
        updates.start()
    }

    @objc private func statusBarResized(_ notification: Notification) {
        guard let bar = notification.object as? NSWindow, bar.level == .statusBar,
              bar.frame.height > 0 else { return }
        NotificationQueue.default.enqueue(Notification(name: Self.configureMenuBar, object: self),
                                          postingStyle: .whenIdle)
    }

    @objc private func configureStatusButton(_ notification: Notification) {
        guard let button = statusItem.button else { return }
        NotificationCenter.default.removeObserver(self, name: Self.configureMenuBar, object: self)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: nil)
        button.target = self
        button.action = #selector(menuBarClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.imagePosition = .imageLeading
        monitor.statusChanged = { [weak self] in self?.updateStatus() }
        updates.statusChanged = { [weak self] in self?.updateStatus() }
        monitor.showPanel = { [weak self] in self?.togglePanel() }
        updateStatus()
    }

    func windowWillClose(_ notification: Notification) { monitor.visible = false }
    func windowDidMiniaturize(_ notification: Notification) { monitor.visible = false }
    func windowDidDeminiaturize(_ notification: Notification) { monitor.visible = true }
    func applicationWillTerminate(_ notification: Notification) { monitor.quit() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if didLaunch { openDashboard() }
        return true
    }

    @objc private func sleeping() { monitor.sleep(true) }
    @objc private func awake() { monitor.sleep(false) }
    @objc private func pause() { monitor.pauseOrResume() }
    @objc private func mark() { if monitor.reviewName == nil { monitor.mark() } }
    @objc private func exportCSV() { showWindow(); monitor.export() }
    @objc private func toggleProbes() { monitor.probeEnabled.toggle() }
    @objc private func checkUpdates() { updates.checkNow() }
    @objc private func toggleDaily() { updates.setDaily(!updates.daily) }

    @objc private func showUpdates() {
        panel?.performClose(nil)
        if updateWindow == nil {
            let details = UpdateDetails(updates: updates) { [weak self] release in
                guard let self, release == updates.available, !updates.checking, updates.failure == nil else { return }
                updateWindow?.close()
                installer.review(release)
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: details))
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.title = "WiFiTrace Updates"
            window.center()
            updateWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        updateWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        panel?.close()
        panel = nil
        // Let AppKit finish closing its own window before application teardown.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }
    @objc private func investigateApps() { investigate(.apps) }
    @objc private func investigateTimings() { investigate(.timings) }

    private func investigate(_ pane: InvestigationPane) {
        guard monitor.ready, !monitor.clearing, !monitor.loadingRecording else { return }
        showWindow()
        monitor.investigation = pane
    }

    @objc private func openDashboard() {
        monitor.openDashboard()
        showWindow()
    }

    private func showWindow() {
        panel?.performClose(nil)
        monitor.visible = true
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func togglePanel() {
        guard let panel, let button = statusItem.button else { return }
        if panel.isShown { panel.performClose(nil); return }
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if let popoverWindow = panel.contentViewController?.view.window, popoverWindow.canBecomeKey {
            popoverWindow.makeKey()
        }
    }

    @objc private func menuBarClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            panel?.performClose(nil)
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(item("Open Dashboard", #selector(openDashboard)))
            menu.addItem(item("Quick View", #selector(togglePanel)))
            let apps = item("Investigate Apps…", #selector(investigateApps))
            let timings = item("Investigate Timings…", #selector(investigateTimings))
            apps.isEnabled = monitor.ready && !monitor.clearing && !monitor.loadingRecording
            timings.isEnabled = apps.isEnabled
            menu.addItem(apps)
            menu.addItem(timings)
            menu.addItem(.separator())
            let flag = item(monitor.wantsMarker ? "Marking…" : "Mark next reading", #selector(mark))
            flag.isEnabled = monitor.running && !monitor.wantsMarker && monitor.reviewName == nil
            menu.addItem(flag)
            menu.addItem(item(monitor.paused ? "Resume sampling" : "Pause sampling", #selector(pause)))
            let probes = item("Measure router delay", #selector(toggleProbes))
            probes.state = monitor.probeEnabled ? .on : .off
            menu.addItem(probes)
            menu.addItem(.separator())
            if let release = updates.reminder {
                menu.addItem(item("Review WiFiTrace \(release.version)…", #selector(showUpdates)))
            }
            menu.addItem(item("Check for Updates…", #selector(checkUpdates)))
            let daily = item("Check daily for updates", #selector(toggleDaily))
            daily.state = updates.daily ? .on : .off
            menu.addItem(daily)
            menu.addItem(.separator())
            menu.addItem(item("Quit WiFiTrace", #selector(quit), "q"))
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else if !monitor.directDashboard {
            togglePanel()
        } else if window.isVisible && window.isKeyWindow {
            window.close()
        } else { openDashboard() }
    }

    private func updateStatus() {
        guard let button = statusItem?.button else { return }
        let row = monitor.latest
        let check = ConnectionCheck(monitor.recentSamples(60))
        let noise = row?.radio.validNoise
        let idle = monitor.paused || monitor.sleeping
        let timedOut = row?.probe == .timeout && monitor.probeEnabled
        var icon = monitor.highNoise ? "wifi.exclamationmark" : "waveform"
        let level = noise.map(String.init) ?? "—"
        let delay = timedOut ? "!" : row?.latency.map { "\(Int($0.rounded())) ms" } ?? "—"
        var title = ""
        switch monitor.menuMetric {
        case .status:
            title = check.short
            icon = check.tone == .problem || check.tone == .caution ? "wifi.exclamationmark" : "wifi"
        case .noise: title = level
        case .delay: title = delay; icon = "timer"
        case .pair: title = level + " · " + delay
        case .graph: break
        case .traffic:
            title = "↓" + Workload.rate(row?.receivedPerSecond) + " ↑" + Workload.rate(row?.sentPerSecond)
        case .icon: break
        }
        if timedOut && monitor.menuMetric != .status { icon = "hourglass" }
        if let row, row.radio.state != .connected { icon = "wifi.slash" }
        if idle { title = ""; icon = "pause.circle" }
        let update = updates.reminder
        button.title = (title.isEmpty ? "" : " " + title) + (update == nil ? "" : " ↑")
        if monitor.menuMetric == .graph && !idle && monitor.probeEnabled && row?.radio.state == .connected {
            button.image = historyImage()
        } else if monitor.menuMetric == .traffic && !idle && !timedOut && row?.radio.state == .connected {
            button.image = nil
        } else {
            let image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
                ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
            button.image = image?.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        }
        button.image?.isTemplate = true
        let info = noise.map { "\($0) dBm noise · \(check.noise.label) · Lower is quieter" } ?? row?.radio.connectionLabel ?? "Starting"
        let status = idle ? "Sampling paused" : check.title + "\n" + info + " · Router " + (row?.delayDescription ?? "—")
        var hint = ""
        if let rhythm = monitor.pattern?.rhythm, let next = rhythm.next, rhythm.supported {
            hint = "\nRepeats about every \(rhythm.interval) · Check around \(next.formatted(.dateTime.hour().minute().second())). Open Timings for evidence."
        }
        if let update { hint += "\nWiFiTrace \(update.version) is available." }
        button.toolTip = "WiFiTrace · " + status + hint + "\nClick for " +
            (monitor.directDashboard ? "the dashboard" : "Quick View") + ". Right-click for controls."
        button.setAccessibilityLabel("WiFiTrace. " + status + hint)
    }

    private func historyImage() -> NSImage {
        let rows = monitor.recentSamples(60)
        let end = rows.last?.time ?? Date()
        var heights = [CGFloat](repeating: 0, count: 30)
        for row in rows where row.usableProbe {
            let index = 29 - min(29, max(0, Int(end.timeIntervalSince(row.time) / 2)))
            let level = row.probe == .timeout ? 16.0 : 1 + 12 * log1p(row.latency ?? 0) / log1p(1200)
            heights[index] = max(heights[index], level)
        }
        let bars = heights
        return NSImage(size: NSSize(width: 60, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            for (i, height) in bars.enumerated() {
                if height > 0 { NSRect(x: CGFloat(i * 2), y: 0, width: 1.35, height: height).fill() }
            }
            return true
        }
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let result = NSMenuItem(title: title, action: action, keyEquivalent: key)
        result.target = self
        return result
    }

    private func makeMenu() {
        let menu = NSMenu()
        let main = NSMenu(title: "WiFiTrace")
        main.addItem(item("Open WiFiTrace", #selector(openDashboard), "o"))
        main.addItem(item("Check for Updates…", #selector(checkUpdates)))
        main.addItem(item("Investigate Apps…", #selector(investigateApps)))
        main.addItem(item("Investigate Timings…", #selector(investigateTimings)))
        main.addItem(item("Mark next reading", #selector(mark), "m"))
        main.addItem(item("Pause or resume", #selector(pause), "p"))
        main.addItem(item("Export range as CSV…", #selector(exportCSV), "e"))
        main.addItem(.separator())
        main.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(item("Quit WiFiTrace", #selector(quit), "q"))
        let parent = NSMenuItem()
        parent.submenu = main
        menu.addItem(parent)
        NSApp.mainMenu = menu
    }
}
