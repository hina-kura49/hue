import Foundation
import AppKit
import HueCore

/// `huectl home …`: designs and previews Home Screens without changing anything on the Mac.
enum HomeCommand {
    static func fail(_ message: String) -> Never { fputs(message + "\n", stderr); exit(2) }

    static func run(_ input: [String]) throws {
        var args = input
        guard let sub = args.first else { fail("usage: huectl home sample|preview|hotspots|dock-plan|contact …") }
        args.removeFirst()
        func option(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
        }
        func flag(_ name: String) -> Bool {
            guard let i = args.firstIndex(of: name) else { return false }
            args.remove(at: i); return true
        }
        func loadLayout() -> HomeScreenLayout {
            guard let path = option("--layout") else { fail("--layout FILE is required") }
            do { return try HomeScreenLayout.decode(Data(contentsOf: URL(fileURLWithPath: path))) }
            catch { fail("can't read \(path): \(error.localizedDescription)") }
        }
        func canvas() -> (Int, Int, Double) {
            let screen = NSScreen.main
            let scale = option("--scale").flatMap(Double.init) ?? Double(screen?.backingScaleFactor ?? 2)
            if let s = option("--size") {
                let parts = s.lowercased().split(separator: "x").compactMap { Int($0) }
                guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { fail("--size WxH, e.g. 2560x1600") }
                return (parts[0], parts[1], scale)
            }
            let f = screen?.frame.size ?? CGSize(width: 1440, height: 900)
            return (Int(f.width * scale), Int(f.height * scale), scale)
        }

        switch sub {
        case "sample":
            guard let out = option("--out") else { fail("--out FILE.json is required") }
            let preset = HomeScreenLayout.Preset(rawValue: option("--preset") ?? "grid") ?? .grid
            var bg = HomeBackground()
            if let img = option("--bg") { bg = .photo((img as NSString).expandingTildeInPath) }
            if let c = option("--color") {
                let parts = c.split(separator: ",").map { RGBA(hex: String($0)) }
                bg = HomeBackground(kind: parts.count > 1 ? .gradient : .color, color: parts[0], color2: parts.count > 1 ? parts[1] : parts[0])
            }
            let style = option("--style").flatMap(IconStyle.init(rawValue:))
            var apps = args.map { $0.hasPrefix("/") ? $0 : "/Applications/\($0).app" }
                .filter { FileManager.default.fileExists(atPath: $0) }
            if apps.isEmpty {
                apps = ["Safari", "Mail", "Calendar", "Notes", "Music", "Photos", "Maps", "Messages"]
                    .flatMap { ["/Applications/\($0).app", "/System/Applications/\($0).app"] }
                    .filter { FileManager.default.fileExists(atPath: $0) }
            }
            var layout = HomeScreenLayout.preset(preset, apps: apps, background: bg)
            if let style { layout.iconStyle = style }
            try layout.encoded().write(to: URL(fileURLWithPath: out)); print(out)

        case "preview":
            let layout = loadLayout()
            guard let out = option("--out") else { fail("--out PNG is required") }
            var options = HomeScreenRenderer.Options(debugHotspots: flag("--debug-hotspots"))
            if let t = option("--time") {
                let p = t.split(separator: ":").compactMap { Int($0) }
                if p.count == 2 { options.now = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) ?? Date() }
            }
            let (w, h, scale) = canvas()
            let r = HomeScreenRenderer.render(layout, width: w, height: h, scale: scale, options: options)
            try writePNG(r.image, to: URL(fileURLWithPath: out))
            print("\(out) (\(w)x\(h) @\(scale)x, \(r.drawnIcons.count) icons)")

        case "hotspots":
            let layout = loadLayout()
            let (w, h, scale) = canvas()
            let g = HomeScreenGeometry(layout: layout, width: w, height: h, scale: scale)
            for i in g.icons {
                let r = i.hotspot
                print("\(Int(r.minX)) \(Int(r.minY)) \(Int(r.width))x\(Int(r.height))  \(i.app)")
            }

        case "dock-plan":
            let layout = loadLayout()
            let dock = HomeScreenStore().dock
            let cmds = dock.plan(layout.dock)
            if cmds.isEmpty { print("# Dock: keep as is (no commands)") }
            for c in cmds { print(c.description) }
            if layout.dock.mode == .minimal {
                print("# \(dock.stagingURL.path) would hold persistent-apps:")
                for app in layout.dock.favorites { print("#   " + (app.isEmpty ? "(spacer)" : app)) }
            }
            print("# Restore: " + dock.restoreCommands.map(\.description).joined(separator: " && "))

        case "contact":
            guard let out = option("--out"), !args.isEmpty else { fail("usage: huectl home contact --out PNG IMAGE...") }
            let images = args.compactMap { readPNG(at: URL(fileURLWithPath: $0)) }
            try writePNG(contactSheet(images), to: URL(fileURLWithPath: out)); print(out)

        default:
            fail("unknown: home \(sub)")
        }
    }

    /// Pictures side by side at a common height, on a dark strip.
    static func contactSheet(_ images: [CGImage], height: Int = 800, gap: Int = 40) -> CGImage {
        let widths = images.map { Int((Double($0.width) * Double(height) / Double($0.height)).rounded()) }
        let w = widths.reduce(0, +) + gap * (images.count + 1), h = height + gap * 2
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            ctx.setFillColor(RGBA(hex: "#111216").cgColor); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high
            var x = gap
            for (img, iw) in zip(images, widths) {
                let r = CGRect(x: x, y: gap, width: iw, height: height)
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil)); ctx.clip()
                ctx.draw(img, in: r)
                ctx.restoreGState()
                x += iw + gap
            }
        }
        return bmp.makeCGImage()
    }
}
