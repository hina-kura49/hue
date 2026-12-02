import AppKit
import HueCore

/// The lightweight login-item mode (`Hue --background`): a menu bar icon plus an FSEvents watcher on
/// /Applications and ~/Applications that re-applies saved styles when an update replaces an app bundle.
///
/// Apps that need an administrator password are never changed silently; they are listed in the menu and
/// re-applied only when the user picks the menu item (which shows the system password dialog). When the
/// privileged helper is installed, no password is needed, so those apps are re-applied with the others.
@MainActor
final class BackgroundAgent: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func run() {
        let app = NSApplication.shared
        let agent = BackgroundAgent()
        app.delegate = agent
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(agent) { app.run() }
    }

    private var statusItem: NSStatusItem?
    private var watcher: FolderWatcher?
    private var pendingCheck: DispatchWorkItem?
    private var lastActivity = L("Watching for app updates.")
    private var adminPending: [String] = []
    private let roots = AppScanner.defaultRoots.map(\.path)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "Hue")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        watcher = FolderWatcher(paths: roots, latency: 5) { [weak self] paths in
            MainActor.assumeIsolated { self?.handle(events: paths) }
        }
        // Catch updates that happened while Hue was not running, then re-check hourly as a safety net.
        scheduleCheck(after: 10)
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck(after: 0) }
        }
    }

    /// Opening Hue.app while the watcher runs reaches this instance; start the window app instead.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openMainApp()
        return false
    }

    private func handle(events: [String]) {
        let store = IconStore()
        let affected = ReapplyPlanner.affected(eventPaths: events, roots: roots, records: Set(store.records.keys))
        // Installers write in several steps; wait for the bundle to settle before looking at it.
        if !affected.isEmpty { scheduleCheck(after: 15) }
    }

    private func scheduleCheck(after seconds: TimeInterval) {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.reapplyLost() } }
        pendingCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func reapplyLost() {
        let store = IconStore()
        let lost = IconApplier.needsReapply(store: store)
        guard !lost.isEmpty else { adminPending = []; return }
        let helper = PrivilegedHelper.state == .installed
        let result = IconApplier.reapplyAll(store: store, admin: helper ? IconApplier.systemAdmin : nil,
                                            onlyLost: true, includeAdmin: helper)
        adminPending = IconApplier.needsReapply(store: store).filter { AppScanner.access(for: URL(fileURLWithPath: $0)).needsAdmin }
        let names = result.rendered.keys.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }.sorted()
        if !names.isEmpty {
            lastActivity = L("Re-applied \(names.formatted(.list(type: .and))) at \(Date().formatted(date: .omitted, time: .shortened)).")
        }
        if !result.failures.isEmpty {
            lastActivity += " " + L("\(result.failures.count) failed (check App Management).")
        }
        statusItem?.button?.image = NSImage(systemSymbolName: adminPending.isEmpty ? "paintpalette" : "paintpalette.fill",
                                            accessibilityDescription: "Hue")
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: L("Hue — auto re-apply is on"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let info = NSMenuItem(title: lastActivity, action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        menu.addItem(.separator())
        if !adminPending.isEmpty {
            menu.addItem(item(L("Re-apply \(adminPending.count) apps that need your password…"), #selector(reapplyAdmin)))
        }
        menu.addItem(item(L("Re-apply now"), #selector(reapplyNow)))
        menu.addItem(item(L("Open Hue"), #selector(openMainAppAction)))
        menu.addItem(.separator())
        menu.addItem(item(L("Turn off auto re-apply"), #selector(turnOff)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func reapplyNow() { reapplyLost() }

    @objc private func reapplyAdmin() {
        NSApp.activate(ignoringOtherApps: true)
        let store = IconStore()
        let jobs: [(AppEntry, IconSettings)] = adminPending.compactMap { p in
            guard let rec = store.records[p], let app = AppScanner.entry(for: URL(fileURLWithPath: p)) else { return nil }
            return (app, rec.settings)
        }
        let r = IconApplier.apply(jobs, store: store, admin: IconApplier.systemAdmin)
        lastActivity = L("Re-applied \(r.succeeded) apps with administrator rights.")
        reapplyLost()
    }

    @objc private func openMainAppAction() { openMainApp() }

    private func openMainApp() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
    }

    @objc private func turnOff() {
        // bootout terminates this process, so it must be the last thing we do.
        LoginItem.disable()
        NSApp.terminate(nil)
    }
}
