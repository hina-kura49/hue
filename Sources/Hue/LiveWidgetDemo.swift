import SwiftUI
import AppKit
import HueCore
import HueWidgets

/// Screenshot helper (HUE_WIDGET_LIVE=<dir>): adds every widget for real — desktop-level windows with the live
/// system glass — over a neutral wallpaper window, then captures only Hue's own windows (`screencapture -l`),
/// never the rest of the screen. Widgets show sample data, nothing asks for permissions, and everything is
/// removed afterwards. Run with HUE_SUPPORT_DIR pointing at a temp folder.
@MainActor
enum LiveWidgetDemo {
    static func run(to dir: String) async {
        let manager = AppDelegate.widgets
        manager.demoMode = true
        manager.removeAll()
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let size = CGSize(width: min(1200, vf.width - 40), height: min(720, vf.height - 40))
        let rect = NSRect(x: vf.minX + 20, y: vf.maxY - 20 - size.height, width: size.width, height: size.height)

        // Neutral wallpaper window at the desktop level, right under the widgets.
        let backdrop = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        backdrop.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        backdrop.collectionBehavior = [.canJoinAllSpaces, .stationary]
        backdrop.isReleasedWhenClosed = false
        let iv = NSImageView(frame: NSRect(origin: .zero, size: size))
        iv.image = NSImage(cgImage: WidgetComposer.neutralWallpaper(size: size, scale: screen.backingScaleFactor))
        iv.imageScaling = .scaleAxesIndependently
        backdrop.contentView = iv
        backdrop.orderFrontRegardless()

        let u = WidgetBoard.unit, m = 40.0
        let ox = rect.minX - vf.minX, oy = vf.maxY - rect.maxY
        let theme = ProcessInfo.processInfo.environment["HUE_WIDGET_LIVE_THEME"] ?? "clear"
        let layout: [(String, WidgetSize, Double, Double, [String: String])] = [
            ("clock", .medium, 0, 0, ["label": "Tokyo"]),
            ("weather", .small, 4, 0, ["city": "Tokyo"]),
            ("system", .large, 0, 2, [:]),
            ("calendar", .medium, 4, 2, [:]),
            ("ccbar", .medium, 4, 4, [:]),
            ("github-stars", .medium, 9, 0, ["repos": "hina-kura49/ccbar\nhina-kura49/jot\nhina-kura49/liwin"]),
            ("photo", .small, 9, 2, ["caption": "Kamakura"]),
            ("command", .small, 11, 2, ["spec": "disk"]),
        ]
        var disk = (try? CommandWidgetSpec.decode(Data(CommandWidgetSpec.exampleJSON.utf8))) ?? CommandWidgetSpec(id: "disk", name: "Disk", display: .gauge)
        disk.approved = disk.fingerprint
        manager.addCommand(disk)
        let photo = try? CustomImageStore.shared.store(WidgetScene.landscape())
        for (kind, sz, gx, gy, opts) in layout {
            guard var inst = await manager.add(kind) else { continue }
            inst.size = sz
            inst.themeOverride = theme
            for (k, v) in opts { inst.options[k] = v }
            if kind == "photo", let photo { inst.options["image"] = photo }
            inst.placements[screen.displayKey] = WidgetPlacement(x: ox + m + gx * u, y: oy + m + gy * u)
            inst.display = screen.displayKey
            manager.update(inst)
            print("added \(kind)")
        }
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        await capture(backdrop: backdrop, manager: manager, to: URL(fileURLWithPath: dir).appendingPathComponent("widgets-live-desktop.png"))
        manager.editing = true
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await capture(backdrop: backdrop, manager: manager, to: URL(fileURLWithPath: dir).appendingPathComponent("widgets-live-edit-mode.png"))
        manager.editing = false

        manager.removeAll()
        manager.removeCommand("disk")
        backdrop.orderOut(nil)
        print("removed all demo widgets")
    }

    /// Captures the backdrop window and each widget window separately and stacks them at their screen positions.
    static func capture(backdrop: NSWindow, manager: DesktopWidgetManager, to url: URL) async {
        let widgetWindows = NSApp.windows.filter { w in manager.windowFrames.contains { $0.number == w.windowNumber } }
        if let img = await WindowCapture.capture([backdrop] + widgetWindows, rect: backdrop.frame) {
            try? writePNG(img, to: url); print("live: \(url.path)"); return
        }
        legacyCapture(backdrop: backdrop, manager: manager, to: url)
    }

    static func legacyCapture(backdrop: NSWindow, manager: DesktopWidgetManager, to url: URL) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("hue-live-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        func shot(_ number: Int) -> CGImage? {
            let file = tmp.appendingPathComponent("\(number).png")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(number)", file.path]
            try? p.run(); p.waitUntilExit()
            return readPNG(at: file)
        }
        guard let base = shot(backdrop.windowNumber) else { print("capture failed (Screen Recording permission?)"); return }
        let scale = CGFloat(base.width) / backdrop.frame.width
        var bmp = Bitmap(cgImage: base, width: base.width, height: base.height)
        bmp.withContext { ctx in
            for (n, f) in manager.windowFrames {
                guard let img = shot(n) else { continue }
                let r = CGRect(x: (f.minX - backdrop.frame.minX) * scale, y: (f.minY - backdrop.frame.minY) * scale,
                               width: CGFloat(img.width), height: CGFloat(img.height))
                ctx.draw(img, in: r)
            }
        }
        try? writePNG(bmp.makeCGImage(), to: url)
        print("live: \(url.path)")
    }
}
