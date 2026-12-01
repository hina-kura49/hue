import SwiftUI
import AppKit
import HueCore
import HueWidgets

/// Screenshot helper (HUE_WIDGET_SCENE=<dir>): composes every widget on a neutral wallpaper with a row of
/// fictional sample icons in the matching style. Uses demo data (no personal calendar, no real usage) and a
/// throwaway widget store; never captures the screen. Run with HUE_SUPPORT_DIR pointing at a temp folder.
@MainActor
enum WidgetScene {
    static func render(to dir: String) async {
        let canvas = CGSize(width: 1440, height: 900)
        let wallpaper = WidgetComposer.neutralWallpaper(size: canvas, scale: 2)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("hue-widget-scene-\(UUID().uuidString)")
        let manager = DesktopWidgetManager(store: WidgetBoardStore(directory: tmp))
        // A fictional "photo": a soft landscape drawn here, so no personal pictures appear.
        let photo = try? CustomImageStore.shared.store(landscape())
        var disk = (try? CommandWidgetSpec.decode(Data(CommandWidgetSpec.exampleJSON.utf8)))
            ?? CommandWidgetSpec(id: "disk", name: "Disk used", display: .gauge)
        disk.approved = disk.fingerprint
        manager.addCommand(disk)
        let live = ProcessInfo.processInfo.environment["HUE_WIDGET_SCENE_LIVE"] != nil
        let repos = ProcessInfo.processInfo.environment["HUE_WIDGET_SCENE_REPOS"] ?? "hina-kura49/ccbar\nhina-kura49/jot\nhina-kura49/acrun\nhina-kura49/liwin"

        func inst(_ kind: String, _ size: WidgetSize, _ options: [String: String] = [:], theme: String) -> WidgetInstance {
            var i = manager.registry.makeInstance(kind)!
            i.size = size; i.themeOverride = theme
            for (k, v) in options { i.options[k] = v }
            return i
        }
        let u = WidgetBoard.unit, m: Double = 60
        for theme in ["clear", "clear-dark", "tinted", "pastel"] {
            let items: [WidgetComposer.Item] = [
                .init(instance: inst("clock", .medium, ["24h": "true", "label": "Tokyo"], theme: theme), origin: CGPoint(x: m, y: m)),
                .init(instance: inst("weather", .small, ["city": "Tokyo"], theme: theme), origin: CGPoint(x: m + 4 * u, y: m)),
                .init(instance: inst("system", .large, theme: theme), origin: CGPoint(x: m, y: m + 2 * u)),
                .init(instance: inst("calendar", .medium, theme: theme), origin: CGPoint(x: m + 4 * u, y: m + 2 * u)),
                .init(instance: inst("ccbar", .medium, theme: theme), origin: CGPoint(x: m + 4 * u, y: m + 4 * u)),
                .init(instance: inst("github-stars", .medium, ["repos": repos], theme: theme), origin: CGPoint(x: canvas.width - m - 4 * u, y: m)),
                .init(instance: inst("photo", .small, ["image": photo ?? "", "caption": "Kamakura"], theme: theme),
                      origin: CGPoint(x: canvas.width - m - 4 * u, y: m + 2 * u)),
                .init(instance: inst("command", .small, ["spec": "disk"], theme: theme), origin: CGPoint(x: canvas.width - m - 2 * u, y: m + 2 * u)),
                .init(instance: inst("weather", .large, ["city": "Kyoto"], theme: theme), origin: CGPoint(x: canvas.width - m - 4 * u, y: m + 4 * u)),
            ]
            guard var img = await WidgetComposer.render(wallpaper: wallpaper, canvas: canvas, items: items, manager: manager,
                                                        scale: 2, liveData: live) else { continue }
            img = withDock(img, theme: theme, scale: 2)
            let url = URL(fileURLWithPath: dir).appendingPathComponent("widgets-\(theme).png")
            try? writePNG(img, to: url)
            print("scene: \(url.path)")
        }
        try? FileManager.default.removeItem(at: tmp)
    }

    /// Adds a Dock-like glass shelf of sample icons in the theme's icon style.
    static func withDock(_ image: CGImage, theme: String, scale: CGFloat) -> CGImage {
        let w = image.width, h = image.height
        var bmp = Bitmap(cgImage: image, width: w, height: h)
        let style = Theme.named(theme) ?? .clear
        let icons = SampleIcons.all.map { s -> CGImage in
            let src = SampleIcons.render(s, size: 512)
            return IconRenderer.render(src, settings: style.make(src), size: 256)
        }
        let iconSize = 76 * scale, gap = 6 * scale
        let shelfW = CGFloat(icons.count) * (iconSize + gap) + 18 * scale, shelfH = iconSize + 18 * scale
        let shelf = CGRect(x: (CGFloat(w) - shelfW) / 2, y: 14 * scale, width: shelfW, height: shelfH)
        bmp.withContext { ctx in
            let path = CGPath(roundedRect: shelf, cornerWidth: 26 * scale, cornerHeight: 26 * scale, transform: nil)
            ctx.addPath(path); ctx.setFillColor(RGBA(1, 1, 1, theme == "clear-dark" ? 0.10 : 0.18).cgColor); ctx.fillPath()
            ctx.addPath(path); ctx.setStrokeColor(RGBA(1, 1, 1, 0.45).cgColor); ctx.setLineWidth(1.2 * scale); ctx.strokePath()
            ctx.interpolationQuality = .high
            for (i, icon) in icons.enumerated() {
                ctx.draw(icon, in: CGRect(x: shelf.minX + 9 * scale + CGFloat(i) * (iconSize + gap), y: shelf.minY + 9 * scale,
                                          width: iconSize, height: iconSize))
            }
        }
        return bmp.makeCGImage()
    }

    /// A simple, fictional sunset-over-the-sea picture.
    static func landscape() -> CGImage {
        let w = 800, h = 800
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            let cs = Bitmap.colorSpace
            let sky = CGGradient(colorsSpace: cs, colors: [RGBA(hex: "#ffcf9f").cgColor, RGBA(hex: "#f49ac1").cgColor,
                                                            RGBA(hex: "#6d6fd8").cgColor] as CFArray, locations: [0, 0.45, 1])!
            ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 330), end: CGPoint(x: 0, y: CGFloat(h)), options: [])
            ctx.setFillColor(RGBA(hex: "#fff3d6").cgColor)
            ctx.fillEllipse(in: CGRect(x: 470, y: 300, width: 150, height: 150))
            ctx.setFillColor(RGBA(hex: "#5a4f9e").cgColor)
            ctx.move(to: CGPoint(x: 0, y: 330)); ctx.addLine(to: CGPoint(x: 180, y: 520)); ctx.addLine(to: CGPoint(x: 330, y: 400))
            ctx.addLine(to: CGPoint(x: 430, y: 470)); ctx.addLine(to: CGPoint(x: 560, y: 330)); ctx.closePath(); ctx.fillPath()
            let sea = CGGradient(colorsSpace: cs, colors: [RGBA(hex: "#3d5ba8").cgColor, RGBA(hex: "#7aa7e0").cgColor] as CFArray, locations: [0, 1])!
            ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: 330))
            ctx.drawLinearGradient(sea, start: .zero, end: CGPoint(x: 0, y: 330), options: []); ctx.restoreGState()
            ctx.setFillColor(RGBA(1, 0.95, 0.85, 0.5).cgColor)
            for i in 0..<9 { ctx.fill(CGRect(x: 500 - i * 6, y: 300 - i * 30, width: 100 + i * 12, height: 5)) }
        }
        return bmp.makeCGImage()
    }
}
