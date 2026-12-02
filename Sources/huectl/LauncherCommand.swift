import Foundation
import AppKit
import HueCore
import HueWidgets

/// `huectl launcher …`: renders launcher previews and checks shortcuts. Nothing on the Mac changes.
enum LauncherCommand {
    static func fail(_ message: String) -> Never { fputs(message + "\n", stderr); exit(2) }

    static func run(_ input: [String]) throws {
        var args = input
        guard let sub = args.first else { fail("usage: huectl launcher preview|overlay|hotkey …") }
        args.removeFirst()
        func option(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
        }
        func options(_ name: String) -> [String] {
            var out: [String] = []
            while let v = option(name) { out.append(v) }
            return out
        }
        func canvas() -> CGSize {
            let parts = (option("--size") ?? "1440x900").split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : CGSize(width: 1440, height: 900)
        }
        func wallpaper(_ size: CGSize) -> CGImage {
            if let p = option("--wallpaper") {
                guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
                      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fail("can't read \(p)") }
                return img
            }
            return MainActor.assumeIsolated { WidgetComposer.neutralWallpaper(size: size) }
        }
        func icons() -> LauncherIconSource {
            var style = IconStyle.original
            if let raw = option("--style") {
                guard let s = IconStyle(rawValue: raw) else { fail("unknown style \(raw)") }
                style = s
            }
            return style == .original ? .current : .styled(style)
        }
        /// --set "Dev=Ghostty,Cursor" (repeatable); apps are names or paths. Missing apps are skipped.
        func sets(columns: Int) -> [LauncherSet] {
            options("--set").map { spec in
                let parts = spec.split(separator: "=", maxSplits: 1).map(String.init)
                let names = (parts.count == 2 ? parts[1] : parts[0]).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                let apps = names.compactMap { $0.hasPrefix("/") ? (LauncherApps.isApp($0) ? $0 : nil) : LauncherApps.find($0) }
                return LauncherSet(name: parts.count == 2 ? parts[0] : "", apps: apps, columns: columns)
            }
        }

        switch sub {
        case "preview":
            guard let out = option("--out") else { fail("usage: huectl launcher preview --out PNG [--wallpaper IMG] [--size WxH] [--style S] [--look icons|glass] [--filter EFFECT[:STRENGTH]] [--columns N] [--icon-size PT] --set NAME=APP,APP …") }
            let size = canvas(), wp = wallpaper(size), source = icons()
            let look: LauncherLook = option("--look") == "glass" ? .glass : .iconsOnly
            var filter = DesktopFilter()
            if let f = option("--filter") {
                let p = f.split(separator: ":")
                guard let e = DesktopFilter.Effect(rawValue: String(p[0])) else { fail("unknown filter \(f)") }
                filter = DesktopFilter(effect: e, strength: p.count > 1 ? Double(p[1]) ?? 0.5 : 0.5)
            }
            let columns = Int(option("--columns") ?? "") ?? 3
            let iconSize = Double(option("--icon-size") ?? "") ?? 60
            let margin = 56.0, gap = 28.0
            var y = margin
            var items: [LauncherComposer.Item] = []
            for var s in sets(columns: columns) {
                s.iconSize = iconSize
                let geo = LauncherGeometry(set: s, look: look)
                items.append(.init(set: s, look: look, origin: CGPoint(x: size.width - margin - geo.size.width, y: y)))
                y += geo.size.height + gap
            }
            let img = MainActor.assumeIsolated {
                LauncherComposer.renderDesktop(wallpaper: wp, canvas: size, items: items, icons: source, filter: filter)
            }
            guard let img else { fail("render failed") }
            try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

        case "overlay":
            guard let out = option("--out") else { fail("usage: huectl launcher overlay --out PNG [--wallpaper IMG] [--size WxH] [--style S] [--query TEXT] --set NAME=APP,APP …") }
            let size = canvas(), wp = wallpaper(size), source = icons()
            let query = option("--query") ?? ""
            let all = sets(columns: 6)
            let img = MainActor.assumeIsolated {
                LauncherComposer.renderOverlay(wallpaper: wp, canvas: size, sets: all, query: query, icons: source)
            }
            guard let img else { fail("render failed") }
            try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

        case "hotkey":
            guard let text = args.first, let h = Hotkey.parse(text) else { fail("usage: huectl launcher hotkey SHORTCUT  (e.g. control+option+space)") }
            let system = MainActor.assumeIsolated { HotkeyCenter.systemShortcuts() }
            let problems = HotkeyCheck.problems(h, system: system)
            print("\(h.display)  (\(h.storageString))")
            if problems.isEmpty { print("no conflicts") }
            for p in problems { print((p.isBlocking ? "blocked: " : "warning: ") + p.message) }
            if !problems.isEmpty { print("suggestion: \(HotkeyCheck.suggestion(system: system, except: h).display)") }

        default:
            fail("usage: huectl launcher preview|overlay|hotkey …")
        }
    }
}
