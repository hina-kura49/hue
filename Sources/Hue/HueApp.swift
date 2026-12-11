import SwiftUI
import AppKit
import HueCore
import HueWidgets

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let widgets = DesktopWidgetManager()
    @MainActor static let launcherOverlay = LauncherOverlay(manager: widgets)
    /// Opens a window scene by id (set by the main window, so launcher widgets can open the Launcher window).
    @MainActor static var openWindowByID: ((String) -> Void)?
    /// The set the Launcher window should show when it opens.
    @MainActor static var pendingLauncherSet: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) rather than from an .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let env = ProcessInfo.processInfo.environment
        if env["HUE_DARK"] != nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if env["HUE_WIDGET_DEMO"] != nil { MainActor.assumeIsolated { Self.widgets.demoMode = true } }
        if env["HUE_NO_WIDGETS"] == nil { MainActor.assumeIsolated { Self.widgets.refreshWindows() } }
        MainActor.assumeIsolated {
            Self.widgets.onEditLauncher = { id in Self.openLauncher(id) }
            // The Home overlay's global shortcut (Carbon hot key: no Accessibility permission needed).
            if env["HUE_NO_HOTKEY"] == nil { Self.launcherOverlay.applyHotkey() }
            if env["HUE_LAUNCHER_SHOW"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Self.launcherOverlay.show() }
            }
        }
        // HUE_SHOT_SIZE=<w>x<h>: resize the main window before a snapshot (to check narrow layouts).
        if let size = env["HUE_SHOT_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                for w in NSApp.windows where w.isVisible && !w.isSheet && w.frame.width > 300 {
                    w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - size[1], width: size[0], height: size[1]), display: true)
                }
            }
        }
        if let dir = env["HUE_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Snapshot.window(to: dir) }
        }
        if let out = env["HUE_APP_SHOT"] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                await AppShot.capture(to: out); NSApp.terminate(nil)
            }
        }
        if let out = env["HUE_WIDGET_LIVE"] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await LiveWidgetDemo.run(to: out); NSApp.terminate(nil)
            }
        }
        if let out = env["HUE_GUIDE_SHOT"] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                await GuideShots.run(to: out); NSApp.terminate(nil)
            }
        }
        if let out = env["HUE_SAVER_SAMPLE"] {
            Task { @MainActor in await SaverDemo.export(to: out); NSApp.terminate(nil) }
        }
        // Keep the lock screen saver's cached values (weather, GitHub…) fresh while Hue runs.
        Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard DesktopWidgetManager.isSaverInstalled else { return }
                Task { @MainActor in _ = try? await Self.widgets.exportLockScreen() }
            }
        }
        if let out = env["HUE_WIDGET_SCENE"] {
            Task { @MainActor in await WidgetScene.render(to: out); NSApp.terminate(nil) }
        }
    }
    /// Keep running while desktop widgets are showing or the Home overlay's shortcut is on.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { !Self.widgets.hasVisibleWidgets && !Self.launcherOverlay.isRegistered }
    }
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Self.widgets.closeAll(); HotkeyCenter.shared.unregister() }
    }

    /// Brings up Hue's Launcher window on a set (from a launcher widget's "Edit Launcher…").
    @MainActor static func openLauncher(_ id: UUID?) {
        pendingLauncherSet = id
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .hueShowLauncherSet, object: nil)
        openWindowByID?("launcher")
    }
}

/// Help › Hue Guide… opens the first-run guide again, from the start.
struct GuideMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(L("Hue Guide…")) {
            if !GuideState.shared.isOpen { GuideState.shared.page = .welcome }
            openWindow(id: "guide")
        }
    }
}

/// Debug helper: renders Hue's visible windows to PNG (HUE_SNAPSHOT=/path/dir[, HUE_SNAPSHOT_NAME=name]).
/// The main window is "<name>.png", a sheet on top of it "<name>-sheet.png". HUE_SNAPSHOT_QUIT=1 quits after.
enum Snapshot {
    @MainActor static func window(to dir: String) {
        let env = ProcessInfo.processInfo.environment
        let name = env["HUE_SNAPSHOT_NAME"] ?? "hue-window-render"
        for window in NSApp.windows where window.isVisible {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let suffix = window.isSheet ? "-sheet" : ""
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name)\(suffix).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("snapshot: \(url.path)")
        }
        if env["HUE_SNAPSHOT_QUIT"] != nil { NSApp.terminate(nil) }
    }
}

/// Entry point: `Hue --background` runs the menu-bar watcher that re-applies icons after app updates;
/// otherwise the normal window app starts.
@main
enum Entry {
    static func main() {
        IconRenderer.loadEnginePreference()
        if CommandLine.arguments.contains("--background") {
            BackgroundAgent.run()
        } else {
            HueApp.main()
        }
    }
}

struct HueApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Hue") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Import Theme…") { model.importTheme() }.keyboardShortcut("o")
                Button("Export Theme…") { model.exportTheme() }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) { GuideMenuButton() }
        }

        Window(L("Hue Guide"), id: "guide") {
            GuideView().environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Window("Desktop Widgets", id: "widgets") {
            WidgetsView().environmentObject(AppDelegate.widgets)
        }
        .defaultSize(width: 860, height: 620)

        Window(L("Launcher"), id: "launcher") {
            LauncherView()
                .environmentObject(AppDelegate.widgets)
                .environmentObject(AppDelegate.launcherOverlay)
                .environmentObject(model)
        }
        .defaultSize(width: 980, height: 720)

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}

/// Screenshot helper (HUE_APP_SHOT=<dir>, HUE_SNAPSHOT_NAME=<name>): puts a neutral wallpaper window right behind
/// Hue's windows and captures only those windows with the live glass (ScreenCaptureKit), never other apps.
@MainActor
enum AppShot {
    static func capture(to dir: String) async {
        let name = ProcessInfo.processInfo.environment["HUE_SNAPSHOT_NAME"] ?? "hue-window"
        let visible = NSApp.windows.filter { $0.isVisible && $0.frame.width > 200 }
        let wanted = ProcessInfo.processInfo.environment["HUE_SHOT_WINDOW"]
        guard let main = visible.first(where: { !$0.isSheet && $0.level == .normal && (wanted == nil || $0.title == wanted) })
        else { print("no window"); return }
        // Keep the whole window on its screen so nothing is cut off.
        if let vf = main.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            let want = main.isSheet || main.title != "Hue" ? main.frame.size : CGSize(width: 1280, height: 820)
            let size = CGSize(width: min(want.width, vf.width - 20), height: min(want.height, vf.height - 20))
            main.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: size.width, height: size.height), display: true)
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        let area = visible.filter { $0 === main || $0.isSheet }.reduce(main.frame) { $0.union($1.frame) }.insetBy(dx: -36, dy: -36)
        let backdrop = NSWindow(contentRect: area, styleMask: [.borderless], backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        let iv = NSImageView(frame: NSRect(origin: .zero, size: area.size))
        iv.image = NSImage(cgImage: WidgetComposer.neutralWallpaper(size: area.size, scale: 2))
        iv.imageScaling = .scaleAxesIndependently
        backdrop.contentView = iv
        backdrop.order(.below, relativeTo: main.windowNumber)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let windows = [backdrop] + visible.filter { $0 === main || $0.isSheet }
        if let img = await WindowCapture.capture(windows, rect: area) {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).png")
            try? writePNG(img, to: url); print("shot: \(url.path)")
        }
        backdrop.orderOut(nil)
    }
}
