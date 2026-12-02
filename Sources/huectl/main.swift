import Foundation
import AppKit
import HueCore
import HueIconFS

// Small command-line companion to the Hue app: previews, apply/restore, and status.

func usage() -> Never {
    print("""
    usage: huectl <command> [options]
      list                                   List apps and whether Hue can change them
      styles  --out FILE APP...              Grid: each app in every style
      backdrop --out FILE [--bg wallpaper|light|dark] [--styles S,S] [--engines apple,hue] [--title T] [--reference IMG] APP...
                                             Styles composited on a backdrop, to judge transparency
      theme   --theme ID --out FILE APP...   Before/after grid for a theme (\(Theme.all.map(\.id).joined(separator: ", ")))
      render  --style S [--color HEX] [--color2 HEX] [--material M] --out FILE APP
      apply   --style S [--color HEX] [--color2 HEX] APP...
      apply-theme --theme ID APP...
      restore APP...  |  restore-all  |  reapply-all  |  status  |  restart-dock
      version                                Print the version
      samples --out DIR [--hard]             Write the fictional sample app icons used in Hue's screenshots
                                             (--hard: icons that need a recipe)
      quality APP...                         Glass quality score per app (how well Clear styles will work)
      import-image [--mode fit|glyph] [--padding 0.12] --style S --out FILE IMAGE
                                             Preview an imported image as an app's icon
      recipe-check FILE...                   Validate recipe JSON files against the recipe schema
      recipe-sheet --out FILE --recipes DIR [--styles S,S] APP...
                                             Auto vs. recipe-tuned glass, with quality scores
      materials --out FILE [--style S] [--photo IMG|sample:KIND] [--bg B] APP...
                                             Every glass material on a backdrop
      photo-theme --out FILE --photo IMG|sample:KIND [--count 5] [--name N] APP...
                                             Palette from a photo and the theme variants it makes
      mosaic --out FILE --photo IMG|sample:KIND APP...
                                             One photo sliced across the apps' plates, as a Dock strip
      dock-order                             Print the apps in the Dock, in order (read-only)
      app-management                         Check whether macOS lets this process modify apps
      helper-script APP                      Print the admin script Hue would run (no changes)
      watcher enable EXE | disable | status  Manage the auto re-apply login item (EXE = Hue.app/Contents/MacOS/Hue)
      launcher preview --out PNG [--wallpaper IMG] [--size WxH] [--style S] [--look icons|glass] [--filter blur:0.5] --set NAME=APP,APP …
                                             Render launcher widgets on a wallpaper (nothing on the Mac changes)
      launcher overlay --out PNG [--wallpaper IMG] [--style S] [--query TEXT] --set NAME=APP,APP …
                                             Render the Home overlay
      launcher hotkey SHORTCUT               Check a shortcut (e.g. control+option+space) against macOS's shortcuts
    --recipe FILE        Use a recipe's glyph tuning (quality, glyph, render)
    --engine apple|hue   Liquid Glass styles: Hue's own renderer (default), or Apple's Icon Composer if you installed it
    Root-owned apps are changed through the macOS administrator prompt (you type your password there).
    APP is a bundle path, a name found in /Applications or ~/Applications, or an icon image file (.png/.svg/.icns…).
    """)
    exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { usage() }
args.removeFirst()

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
}

let store = IconStore()
// --engine apple opts in to Apple's Icon Composer when it is installed (default: Hue's own renderer).
if let e = option("--engine") { IconRenderer.engine = IconRenderer.Engine(rawValue: e) ?? .hue }
// --recipe FILE: use a recipe's glyph tuning (quality, glyph, render).
let recipeArg: Recipe? = {
    guard let f = option("--recipe") else { return nil }
    do { return try Recipe.decode(Data(contentsOf: URL(fileURLWithPath: f))) } catch {
        fputs("\(error.localizedDescription)\n", stderr); exit(1)
    }
}()
let light = args.contains("--light")
args.removeAll { $0 == "--light" }

func resolveApp(_ s: String) -> AppEntry {
    // An icon image file stands in for an app (demo images use fictional or our own icons, never other brands).
    if SampleIcons.isImagePath(s), FileManager.default.fileExists(atPath: s) {
        let name = ((s as NSString).lastPathComponent as NSString).deletingPathExtension
        return AppEntry(path: (s as NSString).standardizingPath.hasPrefix("/") ? s : FileManager.default.currentDirectoryPath + "/" + s,
                        name: name, bundleID: nil, access: .writable, isAppStore: false)
    }
    if s.hasPrefix("/"), let e = AppScanner.entry(for: URL(fileURLWithPath: s)) { return e }
    let all = AppScanner.scan(includeSystem: true)
    if let e = all.first(where: { $0.name.caseInsensitiveCompare(s) == .orderedSame }) { return e }
    fputs("app not found: \(s)\n", stderr); exit(1)
}

func settingsFromOptions() -> IconSettings {
    guard let st = option("--style"), let style = IconStyle(rawValue: st) else { usage() }
    var s = IconSettings(style: style)
    s.tuning = recipeArg?.tuning(for: style)
    if let m = option("--material") { s.material = GlassMaterial(rawValue: m) }
    if let c = option("--color") { s.primary = RGBA(hex: c) }
    if let c = option("--color2") { s.secondary = RGBA(hex: c) }
    return s
}

/// Stores a photo (a file, or "sample:dusk|lagoon|bloom") in Hue's image folder and returns its name.
/// Set HUE_SUPPORT_DIR to keep demo photos away from your real Hue data.
func storePhoto(_ arg: String) throws -> String {
    if arg.hasPrefix("sample:"), let kind = SamplePhotos.Kind(rawValue: String(arg.dropFirst(7))) {
        return try CustomImageStore.shared.store(SamplePhotos.render(kind), maxPixels: Mosaic.maxPhotoPixels)
    }
    return try CustomImageStore.shared.importImage(at: URL(fileURLWithPath: arg), maxPixels: Mosaic.maxPhotoPixels)
}

func report(_ failures: [String: Error]) {
    for (p, e) in failures { fputs("FAILED \(p): \(e.localizedDescription)\n", stderr) }
}

switch command {
case "list":
    for a in AppScanner.scan(includeSystem: true) {
        let mark = store.records[a.path] != nil ? "*" : " "
        print("\(mark) \(a.access.label.padding(toLength: 28, withPad: " ", startingAt: 0)) \(a.isAppStore ? "[App Store] " : "")\(a.name)")
    }

case "styles":
    guard let out = option("--out") else { usage() }
    let apps = args.map(resolveApp)
    let variants: [IconSettings] = [
        .original,
        IconSettings(style: .tint, primary: RGBA(hex: "#ff7a59")),
        IconSettings(style: .monochrome),
        IconSettings(style: .duotone, primary: RGBA(hex: "#2b1055"), secondary: RGBA(hex: "#7ee8fa")),
        IconSettings(style: .clear, primary: .white),
        IconSettings(style: .clearDark, primary: .white),
        IconSettings(style: .tinted, primary: Theme.tintedColor),
        IconSettings(style: .dark),
        IconSettings(style: .glass, primary: .white),
    ]
    let rows = apps.map { app -> [CGImage] in
        let src = IconApplier.sourceIcon(for: app.path, store: store)
        return variants.map { IconRenderer.render(src, settings: $0, size: 320) }
    }
    let img = PreviewSheet.grid(rows: rows, rowLabels: apps.map(\.name), columnLabels: variants.map(\.style.label), title: "Hue — styles", dark: !light)
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

case "backdrop":
    // Styles x apps composited straight onto a wallpaper / light / dark backdrop, to judge translucency.
    guard let out = option("--out") else { usage() }
    let bg = PreviewSheet.Backdrop(rawValue: option("--bg") ?? "wallpaper") ?? .wallpaper
    let title = option("--title")
    let reference = option("--reference").flatMap { readPNG(at: URL(fileURLWithPath: $0)) }
    let engines = (option("--engines") ?? IconRenderer.engine.rawValue).split(separator: ",").compactMap { IconRenderer.Engine(rawValue: String($0)) }
    let styles = (option("--styles") ?? "original,clear,clear-dark,tinted,dark,glass").split(separator: ",").compactMap { IconStyle(rawValue: String($0)) }
    let apps = args.map(resolveApp)
    let sources = apps.map { IconApplier.sourceIcon(for: $0.path, store: store) }
    // --engines apple,hue renders each Liquid Glass style with both engines, one row each.
    var rows: [[CGImage]] = [], rowLabels: [String] = []
    for style in styles {
        let liquid = [.clear, .clearDark, .tinted, .dark].contains(style)
        for engine in (liquid ? engines : [.hue]) {
            IconRenderer.engine = engine
            rows.append(sources.map { src in
                let s = Theme.all.first(where: { $0.id == style.rawValue })?.make(src)
                    ?? (style == .tint ? IconSettings(style: .tint, primary: RGBA(hex: "#ff7a59"))
                        : style == .duotone ? IconSettings(style: .duotone, primary: RGBA(hex: "#2b1055"), secondary: RGBA(hex: "#7ee8fa"))
                        : IconSettings(style: style, primary: style == .tinted ? Theme.tintedColor : .white))
                return IconRenderer.render(src, settings: s, size: 280)
            })
            let actual = IconRenderer.effectiveEngine(for: style)
            rowLabels.append(liquid && engines.count > 1 ? "\(style.label)\n(\(actual == .apple ? "Apple" : "Hue"))" : style.label)
        }
    }
    let img = PreviewSheet.backdropSheet(rows: rows, rowLabels: rowLabels, columnLabels: apps.map(\.name),
                                         backdrop: bg, title: title ?? "Hue — \(bg.rawValue) backdrop", reference: reference)
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

case "theme":
    guard let id = option("--theme"), let theme = Theme.named(id), let out = option("--out") else { usage() }
    let apps = args.map(resolveApp)
    // Two apps per row: before, after, before, after.
    var rows: [[CGImage]] = [], labels: [String] = []
    var i = 0
    while i < apps.count {
        var row: [CGImage] = []; var names: [String] = []
        for app in apps[i..<min(i + 2, apps.count)] {
            let src = IconApplier.sourceIcon(for: app.path, store: store)
            row += [IconRenderer.render(src, settings: .original, size: 320), IconRenderer.render(src, settings: theme.make(src), size: 320)]
            names.append(app.name)
        }
        while row.count < 4 { row.append(Bitmap(width: 8, height: 8).makeCGImage()) }
        rows.append(row); labels.append(names.joined(separator: " / ")); i += 2
    }
    let img = PreviewSheet.grid(rows: rows, rowLabels: labels, columnLabels: ["Before", "After", "Before", "After"],
                                title: "Hue — \(theme.name) theme", dark: !light)
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

case "render":
    let s = settingsFromOptions()
    guard let out = option("--out"), let name = args.first else { usage() }
    let src = IconApplier.sourceIcon(for: resolveApp(name).path, store: store)
    try writePNG(IconRenderer.render(src, settings: s), to: URL(fileURLWithPath: out)); print(out)

case "apply":
    let s = settingsFromOptions()
    for app in args.map(resolveApp) {
        do { try IconApplier.apply(s, to: app, store: store, admin: IconApplier.systemAdmin); print("applied \(s.style.rawValue) to \(app.path)") }
        catch { fputs("FAILED \(app.path): \(error.localizedDescription)\n", stderr) }
    }

case "apply-theme":
    guard let id = option("--theme"), let theme = Theme.named(id) else { usage() }
    for app in args.map(resolveApp) {
        let s = theme.make(IconApplier.sourceIcon(for: app.path, store: store))
        do { try IconApplier.apply(s, to: app, store: store, admin: IconApplier.systemAdmin); print("applied \(theme.name) to \(app.path)") }
        catch { fputs("FAILED \(app.path): \(error.localizedDescription)\n", stderr) }
    }

case "restore":
    for app in args.map(resolveApp) {
        do { try IconApplier.restore(app.path, store: store, admin: IconApplier.systemAdmin); print("restored \(app.path)") }
        catch { fputs("FAILED \(app.path): \(error.localizedDescription)\n", stderr) }
    }

case "restore-all":
    report(IconApplier.restoreAll(store: store, admin: IconApplier.systemAdmin)); print("records left: \(store.records.count)")

case "reapply-all":
    let r = IconApplier.reapplyAll(store: store, admin: IconApplier.systemAdmin)
    report(r.failures); print("re-applied \(r.succeeded)")

case "status":
    print("store: \(store.fileURL.path)")
    for (p, r) in store.records.sorted(by: { $0.key < $1.key }) {
        print("\(r.settings.style.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0)) \(IconApplier.hasCustomIcon(p) ? "ok  " : "LOST") \(p)")
    }

case "restart-dock":
    IconApplier.restartDock()

case "version", "--version":
    print("huectl \(HueInfo.version)")
    print("Icon Composer: \(IconComposer.tool ?? "not found (Hue's own renderer is used)")")

case "glyph":
    guard let out = option("--out"), let name = args.first else { usage() }
    let (img, kind) = IconRenderer.glyphPreview(IconApplier.sourceIcon(for: resolveApp(name).path, store: store),
                                                tuning: recipeArg?.tuning(for: .clear))
    try writePNG(img, to: URL(fileURLWithPath: out)); print("\(out) (\(kind))")

case "samples":
    guard let out = option("--out") else { usage() }
    if args.contains("--hard") {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for n in SampleIcons.hardNames {
            let url = URL(fileURLWithPath: out).appendingPathComponent("\(n).png")
            try writePNG(SampleIcons.renderHard(n), to: url); print(url.path)
        }
    } else {
        for url in try SampleIcons.write(to: URL(fileURLWithPath: out)) { print(url.path) }
    }

case "quality":
    for app in args.map(resolveApp) {
        let q = GlassQuality.assess(IconApplier.sourceIcon(for: app.path, store: store), tuning: recipeArg?.tuning(for: .clear))
        if ProcessInfo.processInfo.environment["HUE_VERBOSE"] != nil { print(String(format: "   cov %.3f frag %d edge %.2f var %.3f", q.coverage, q.fragments, q.edgeRatio, q.colorVariance)) }
        print(String(format: "%.2f %@ %-10@ %@%@", q.score, q.isLow ? "LOW" : "ok ", q.method, app.name,
                     q.reasons.isEmpty ? "" : "  (" + q.reasons.joined(separator: "; ") + ")"))
    }

case "import-image":
    guard let out = option("--out") else { usage() }
    let mode = CustomIcon.Mode(rawValue: option("--mode") ?? "fit") ?? .fit
    let padding = Double(option("--padding") ?? "0.12") ?? 0.12
    var s = settingsFromOptions()
    guard let file = args.first else { usage() }
    let images = CustomImageStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("hue-import-preview"))
    let name = try images.importImage(at: URL(fileURLWithPath: file))
    guard let img = images.image(named: name) else { usage() }
    let src = CustomImageComposer.compose(img, custom: CustomIcon(file: name, mode: mode, padding: padding))
    s.custom = nil
    try writePNG(IconRenderer.render(src, settings: s), to: URL(fileURLWithPath: out)); print(out)

case "watcher":
    switch args.first {
    case "enable":
        guard args.count > 1 else { usage() }
        try LoginItem.enable(executable: args[1]); print("enabled: \(LoginItem.plistURL.path)")
    case "disable":
        LoginItem.disable(); print("disabled")
    default:
        print(LoginItem.isEnabled ? "enabled -> \(LoginItem.installedExecutable ?? "?")" : "disabled")
    }

case "recipe-check":
    var bad = 0
    for f in args {
        do {
            let r = try Recipe.decode(Data(contentsOf: URL(fileURLWithPath: f)))
            if !HueVersion.supports(r.minHueVersion) { print("WARN \(f): needs Hue \(r.minHueVersion ?? "")") }
            print("ok   \(f) (\(r.bundleID))")
        } catch { print("FAIL \(f): \(error.localizedDescription)"); bad += 1 }
    }
    exit(bad == 0 ? 0 : 1)

case "recipe-sheet":
    guard let out = option("--out"), let dir = option("--recipes") else { usage() }
    let styles = (option("--styles") ?? "clear,tinted").split(separator: ",").compactMap { IconStyle(rawValue: String($0)) }
    let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
    var recipes: [String: Recipe] = [:]
    for f in files where f.hasSuffix(".json") {
        if let r = try? Recipe.decode(Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(f))) { recipes[r.bundleID] = r }
    }
    let apps = args.map(resolveApp)
    let sources = apps.map { IconApplier.sourceIcon(for: $0.path, store: store) }
    // Image files stand in for apps: "<bundle id>.png" picks the recipe of that bundle ID.
    func recipe(_ app: AppEntry) -> Recipe? {
        recipes[app.bundleID ?? ""] ?? recipes[((app.path as NSString).lastPathComponent as NSString).deletingPathExtension]
            ?? recipes.values.first { $0.name == app.name }
    }
    var rows: [[CGImage]] = [], labels: [String] = []
    for style in styles {
        for tuned in [false, true] {
            rows.append(zip(apps, sources).map { app, src in
                var s = IconSettings(style: style, primary: style == .tinted ? Theme.tintedColor : .white)
                if tuned, let r = recipe(app) {
                    s.tuning = r.tuning(for: style)
                    if let c = r.tweak(for: style)?.color { s.primary = RGBA(hex: c) }
                }
                return IconRenderer.render(src, settings: s, size: 280)
            })
            labels.append(tuned ? "\(style.label)\nwith recipe" : "\(style.label)\nautomatic")
        }
    }
    let names = zip(apps, sources).map { app, src -> String in
        let a = GlassQuality.assess(src), r = recipe(app).map { GlassQuality.assess(src, tuning: $0.tuning(for: .clear)) }
        return "\(app.name)  \(Int(a.score * 100))→\(Int((r ?? a).score * 100))"
    }
    let img = PreviewSheet.backdropSheet(rows: rows, rowLabels: labels, columnLabels: names, backdrop: .wallpaper,
                                         title: option("--title") ?? "Hue recipes — automatic vs. tuned (glass quality before→after)")
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

case "materials":
    guard let out = option("--out") else { usage() }
    let style = IconStyle(rawValue: option("--style") ?? "clear") ?? .clear
    let bg = PreviewSheet.Backdrop(rawValue: option("--bg") ?? "wallpaper") ?? .wallpaper
    let photoName = try option("--photo").map { try storePhoto($0) }
    let apps = args.map(resolveApp)
    let sources = apps.map { IconApplier.sourceIcon(for: $0.path, store: store) }
    let rows = GlassMaterial.allCases.map { m in
        sources.map { src in
            IconRenderer.render(src, settings: IconSettings(style: style, primary: style == .tinted ? Theme.tintedColor : .white,
                                                            material: m, materialPhoto: photoName), size: 280)
        }
    }
    let img = PreviewSheet.backdropSheet(rows: rows, rowLabels: GlassMaterial.allCases.map(\.label), columnLabels: apps.map(\.name),
                                         backdrop: bg, title: option("--title") ?? "Hue glass materials — \(style.label)")
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)

case "photo-theme":
    guard let out = option("--out"), let photoArg = option("--photo") else { usage() }
    let count = Int(option("--count") ?? "5") ?? 5
    let file = try storePhoto(photoArg)
    guard let photo = CustomImageStore.shared.image(named: file) else { usage() }
    let theme = PhotoTheme.make(name: option("--name") ?? "Photo", palette: Palette.extract(photo, count: count), photoFile: file)
    let apps = args.map(resolveApp)
    let sources = apps.map { IconApplier.sourceIcon(for: $0.path, store: store) }
    let variants = PhotoTheme.Variant.allCases
    let rows = variants.map { v in sources.map { IconRenderer.render($0, settings: theme.settings(v), size: 280) } }
    let banner = PreviewSheet.paletteBanner(photo: photo, theme: theme)
    let img = PreviewSheet.backdropSheet(rows: rows, rowLabels: variants.map(\.label), columnLabels: apps.map(\.name),
                                         backdrop: .wallpaper, title: option("--title") ?? "Theme from photo — \(theme.name)",
                                         reference: banner)
    try writePNG(img, to: URL(fileURLWithPath: out)); print(out)
    print("palette: " + theme.palette.joined(separator: " ") + "  accent \(theme.accent)")

case "mosaic":
    guard let out = option("--out"), let photoArg = option("--photo") else { usage() }
    let file = try storePhoto(photoArg)
    guard let photo = CustomImageStore.shared.image(named: file) else { usage() }
    let apps = args.map(resolveApp)
    let settings = Mosaic.settings(photo: file, count: apps.count)
    let icons = zip(apps, settings).map { app, s in IconRenderer.render(IconApplier.sourceIcon(for: app.path, store: store), settings: s, size: 256) }
    let strip = Mosaic.strip(icons, iconSize: 160, gap: 4)
    try writePNG(PreviewSheet.mosaicSheet(photo: photo, count: apps.count, strip: strip,
                                          title: option("--title") ?? "Photo mosaic — one picture across \(apps.count) icons"),
                 to: URL(fileURLWithPath: out))
    print(out)

case "dock-order":
    for t in DockOrder.read() { print("\(t.bundleID ?? "-")  \(t.path ?? "")") }

case "app-management":
    let s = AppManagement.status(of: AppScanner.scan())
    print(s == .allowed ? "allowed" : s == .denied ? "denied: allow this app in System Settings › Privacy & Security › App Management" : "unknown")

case "helper-script":
    guard let name = args.first else { usage() }
    let app = resolveApp(name)
    print(AdminIconWriter.script(helper: AdminIconWriter.helperURL?.path ?? "hue-helper",
                                 commands: [.setIcon(app: app.path, source: "/tmp/prepared")], prompt: "Hue wants to change an icon."))

case "launcher":
    try LauncherCommand.run(args)

default:
    usage()
}
