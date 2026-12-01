import SwiftUI
import AppKit
import HueCore
import HueWidgets

/// "Show on lock screen saver" for one widget.
struct LockVisibilityPicker: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let instance: WidgetInstance

    var body: some View {
        Picker("Show on lock screen saver", selection: Binding(get: { LockPrivacy.visibility(of: instance) }, set: { v in
            var n = instance; LockPrivacy.set(v, on: &n); manager.update(n)
        })) {
            ForEach(LockVisibility.allCases) { v in
                Text(v == LockPrivacy.defaultVisibility(for: instance.kind) ? L("\(v.label) (default)") : v.label).tag(v)
            }
        }
    }
}

/// Hue › Desktop Widgets › Lock Screen: the screen saver's layout, privacy and installation.
struct LockScreenView: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @State private var installed = DesktopWidgetManager.isSaverInstalled
    @State private var status: String?
    @State private var busy = false
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section { setupCard }
            Section {
                Text("macOS shows the screen saver before the lock screen and while it waits for your password, so **anyone at your Mac can see it**. Choose below what each widget shows there.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("The screen saver runs in Apple's sandboxed screen saver host. It has no network access or passwords of its own: Hue copies the layout, the last weather and GitHub values it fetched, and the pictures it needs into ~/Library/Application Support/Hue/LockScreen, and refreshes them while Hue runs.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Layout") {
                Picker("Widgets", selection: settings(\.source)) {
                    ForEach(SaverSettings.Source.allCases) { Text($0.label).tag($0) }
                }
                Picker("Arrangement", selection: settings(\.arrangement)) {
                    ForEach(SaverSettings.Arrangement.allCases) { Text($0.label).tag($0) }
                }
                .disabled(manager.board.saver.source != .desktop)
                .help(manager.board.saver.source == .desktop ? "" : L("Presets are always centered. Choose “My desktop widgets” to change this."))
                if manager.board.saver.source != .desktop {
                    Text("Arrangement only applies to “My desktop widgets”. Presets are always centered.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Backdrop", selection: settings(\.backdrop)) {
                    ForEach(SaverSettings.Backdrop.allCases) { Text($0.label).tag($0) }
                }
            }
            Section {
                if manager.board.widgets.isEmpty {
                    Text("You have no desktop widgets yet. Add some with “Add Widget”, or pick a preset under Layout › Widgets.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(manager.board.widgets) { inst in
                    let module = manager.registry.widget(inst.kind)
                    HStack {
                        Label(module?.name ?? inst.kind, systemImage: module?.symbol ?? "questionmark.square")
                        Spacer()
                        Picker("", selection: Binding(get: { LockPrivacy.visibility(of: inst) }, set: { v in
                            var n = inst; LockPrivacy.set(v, on: &n); manager.update(n)
                        })) {
                            ForEach(LockVisibility.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                }
            } header: {
                Text("Show on lock screen saver")
            } footer: {
                Text("By default only the clock, weather, system and photo widgets are shown. Calendar is redacted to a count (“3 events today”, no titles). Coding plan usage, GitHub and custom JSON widgets are hidden until you turn them on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let status {
                Section { Text(status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .formStyle(.grouped)
        .onAppear { installed = DesktopWidgetManager.isSaverInstalled }
        .confirmationDialog("Remove Hue's screen saver?", isPresented: $confirmUninstall) {
            Button("Remove Screen Saver", role: .destructive) { uninstall() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes Hue.saver and the files it shows. If Hue is your screen saver now, pick another one in System Settings.")
        }
    }

    /// The state of the screen saver and the one next step, in plain words.
    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: installed ? "checkmark.seal.fill" : "lock.display")
                    .font(.system(size: 30)).foregroundStyle(installed ? Color.green : Color.secondary)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(installed ? L("Screen saver installed") : L("Show your widgets on the lock screen")).font(.title3.bold())
                    Text(installed
                         ? L("To use it, choose “Hue” in System Settings › Screen Saver. After you change widgets, press Update.")
                         : L("Hue adds a screen saver with your widgets in Liquid Glass. Set up copies it to your Mac and opens Screen Saver settings, where you choose “Hue” yourself. Hue never changes your screen saver or lock settings."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) }
                HueButton(installed ? L("Update") : L("Set up…"), kind: .prominent,
                          unavailable: busy ? L("Working… please wait a moment.") : nil,
                          help: installed ? L("Copy the newest version and your current widgets") : L("Install Hue's screen saver and open Screen Saver settings")) {
                    install()
                }
                HueButton(L("Open Screen Saver Settings"), help: L("System Settings › Screen Saver")) { SaverInstaller.openSettings() }
                Spacer()
                if installed {
                    HueButton(L("Remove…"), unavailable: busy ? L("Working… please wait a moment.") : nil,
                              help: L("Delete Hue's screen saver from this Mac")) { confirmUninstall = true }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func settings<T>(_ key: WritableKeyPath<SaverSettings, T>) -> Binding<T> {
        Binding(get: { manager.board.saver[keyPath: key] }, set: { var s = manager.board.saver; s[keyPath: key] = $0; manager.setSaver(s) })
    }

    private func install() {
        busy = true
        Task {
            defer { busy = false }
            do {
                try SaverInstaller.install()
                let layout = try await manager.exportLockScreen()
                installed = true
                status = L("Installed. \(layout.items.count) widgets on the lock screen.")
                SaverInstaller.openSettings()
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func uninstall() {
        do {
            try SaverInstaller.uninstall()
            installed = false
            status = L("Removed Hue.saver and its exported data. If Hue was your screen saver, pick another one in System Settings.")
        } catch {
            status = error.localizedDescription
        }
    }
}

/// Copies the bundled Hue.saver into ~/Library/Screen Savers.
@MainActor
enum SaverInstaller {
    enum InstallError: LocalizedError {
        case notBundled
        var errorDescription: String? { L("Hue.saver isn't included in this build. Run scripts/make-saver.sh (or scripts/make-app.sh).") }
    }

    /// Inside Hue.app (Contents/Resources/Hue.saver), or build/Hue.saver next to a development build.
    static var bundledSaver: URL? {
        if let u = Bundle.main.url(forResource: "Hue", withExtension: "saver") { return u }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = dir.appendingPathComponent("build/Hue.saver")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    static func install() throws {
        guard let src = bundledSaver else { throw InstallError.notBundled }
        let dest = DesktopWidgetManager.installedSaverURL
        let fm = FileManager.default
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: src, to: dest)
        // The host keeps an old copy loaded; ask it to quit so the new one is used next time.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["legacyScreenSaver"]
        task.standardError = FileHandle.nullDevice; task.standardOutput = FileHandle.nullDevice
        try? task.run()
    }

    static func uninstall() throws {
        let dest = DesktopWidgetManager.installedSaverURL
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        DesktopWidgetManager.removeLockScreenExport()
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}
