import Foundation
import CoreGraphics

/// "Apple-rendered" mode: when Apple's Icon Composer is installed (inside Xcode 26+ or as the free standalone
/// app), Hue builds a small Icon Composer document per app — the separated glyph as a layer — and asks Apple's
/// `ictool` to render the Liquid Glass appearance. Hue never ships `ictool`; it only runs the copy the user has.
public enum IconComposer {

    // MARK: Locating ictool

    static let relativeTool = "Contents/Executables/ictool"

    /// Candidate Icon Composer apps, most specific first.
    static func candidateApps(fileManager fm: FileManager = .default) -> [String] {
        var apps: [String] = []
        let home = fm.homeDirectoryForCurrentUser.path
        for dir in ["/Applications", home + "/Applications"] {
            apps.append(dir + "/Icon Composer.app")
            let entries = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
            for e in entries.sorted().reversed() where e.hasPrefix("Xcode") && e.hasSuffix(".app") {
                apps.append(dir + "/" + e + "/Contents/Applications/Icon Composer.app")
            }
        }
        return apps
    }

    /// Path to an executable `ictool`, or nil when Icon Composer isn't installed.
    /// `HUE_ICTOOL` overrides the search (an empty value disables Apple rendering).
    public static func locate(environment: [String: String] = ProcessInfo.processInfo.environment,
                              fileManager fm: FileManager = .default) -> String? {
        if let forced = environment["HUE_ICTOOL"] {
            return forced.isEmpty || !fm.isExecutableFile(atPath: forced) ? nil : forced
        }
        for app in candidateApps(fileManager: fm) {
            let tool = app + "/" + relativeTool
            if fm.isExecutableFile(atPath: tool) { return tool }
        }
        return nil
    }

    nonisolated(unsafe) static var cachedTool: String?? = nil

    /// The located tool, looked up once per process.
    public static var tool: String? {
        if let c = cachedTool { return c }
        let t = locate()
        cachedTool = .some(t)
        return t
    }

    public static var isAvailable: Bool { tool != nil }

    /// Where users can get Icon Composer when it's missing.
    public static let downloadURL = URL(string: "https://developer.apple.com/icon-composer/")!

    // MARK: Documents

    public enum Rendition: String, CaseIterable, Sendable {
        case defaultLook = "Default", dark = "Dark", tintedLight = "TintedLight", tintedDark = "TintedDark"
        case clearLight = "ClearLight", clearDark = "ClearDark"
    }

    /// The JSON of a one-layer Icon Composer document: the glyph over an automatic gradient of `fill`.
    static func documentJSON(fill: RGBA) -> String {
        let c = String(format: "srgb:%.5f,%.5f,%.5f,1.00000", fill.r, fill.g, fill.b)
        return """
        {
          "fill" : { "automatic-gradient" : "\(c)" },
          "groups" : [
            {
              "layers" : [ { "image-name" : "glyph.png", "name" : "glyph" } ],
              "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
              "translucency" : { "enabled" : true, "value" : 0.5 },
              "specular" : true
            }
          ],
          "supported-platforms" : { "squares" : "shared" }
        }
        """
    }

    /// Writes `<dir>/hue.icon`. `glyph` is drawn on the Icon Composer canvas, which is the icon body itself
    /// (full bleed), so pass it already cropped to the body.
    static func writeDocument(glyph: CGImage, fill: RGBA, in dir: URL) throws -> URL {
        let doc = dir.appendingPathComponent("hue.icon")
        let assets = doc.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try writePNG(glyph, to: assets.appendingPathComponent("glyph.png"))
        try Data(documentJSON(fill: fill).utf8).write(to: doc.appendingPathComponent("icon.json"))
        return doc
    }

    /// Runs ictool. Returns the rendered body (size x size, full bleed) or nil on any failure.
    static func export(_ doc: URL, rendition: Rendition, size: Int, tool: String,
                       tint: (hue: Double, strength: Double)? = nil) -> CGImage? {
        let out = doc.deletingLastPathComponent().appendingPathComponent("\(rendition.rawValue).png")
        var args = [doc.path, "--export-image", "--output-file", out.path, "--platform", "macOS",
                    "--rendition", rendition.rawValue, "--width", "\(size)", "--height", "\(size)", "--scale", "1"]
        if let tint { args += ["--tint-color", String(format: "%.4f", tint.hue), "--tint-strength", String(format: "%.4f", tint.strength)] }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return readPNG(at: out)
    }

    // MARK: Rendering a Hue style

    /// Renders `style` with Apple's renderer, or nil when ictool is missing, the style has no Apple
    /// counterpart, or ictool fails (callers then fall back to Hue's own renderer).
    public static func render(_ source: CGImage, settings: IconSettings, size: Int = 1024, tool: String? = tool) -> Bitmap? {
        guard let tool else { return nil }
        let rendition: Rendition
        switch settings.style {
        case .clear: rendition = .clearLight
        case .clearDark: rendition = .clearDark
        case .tinted: rendition = .clearLight  // Keyed like Clear, then the glyph takes the color.
        case .dark: rendition = .dark
        default: return nil
        }
        let src = Bitmap(cgImage: source, width: 1024, height: 1024)
        var (glyph, kind) = IconRenderer.extractGlyph(src)
        var glyphScale = 1.0
        if kind == .inset {
            if settings.style == .dark { glyphScale = 0.72 } else { glyph = IconRenderer.luminanceGlyph(src); glyphScale = 0.9 }
        } else if kind == .shaped {
            glyphScale = 0.82
        }
        // Apple's Dark keeps glyph colors as they are; lift black marks so they don't vanish on the dark plate.
        if settings.style == .dark && kind != .inset { IconRenderer.liftDarkGrays(&glyph) }
        // Icon Composer's canvas is the body: crop the 824pt body out of the 1024pt macOS grid.
        let canvas = 1024
        var layer = Bitmap(width: canvas, height: canvas)
        let g = glyph.makeCGImage()
        layer.withContext { ctx in
            ctx.interpolationQuality = .high
            let k = Double(canvas) / 824 * glyphScale
            let w = 1024 * k
            let origin = (Double(canvas) - w) / 2
            if kind == .inset && settings.style == .dark {
                ctx.addPath(IconRenderer.squirclePath(in: CGRect(x: origin + 100 * k, y: origin + 100 * k, width: 824 * k, height: 824 * k)))
                ctx.clip()
            }
            ctx.draw(g, in: CGRect(x: origin, y: origin, width: w, height: w))
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-ictool-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let body = Int((Double(size) * 824 / 1024).rounded())
        guard let doc = try? writeDocument(glyph: layer.makeCGImage(), fill: backgroundColor(src), in: dir),
              let rendered = export(doc, rendition: rendition, size: body, tool: tool) else { return nil }
        var flat = Bitmap(cgImage: rendered, width: body, height: body)
        switch settings.style {
        case .clear: flat = seeThrough(flat, ink: .white, dark: false)
        case .clearDark: flat = seeThrough(flat, ink: .white, dark: true)
        case .tinted: flat = seeThrough(flat, ink: settings.primary.withAlpha(1), dark: false)
        default: break
        }
        return placeOnGrid(flat, size: size)
    }

    /// Average color just inside the body's corners (the icon's own background), used as the fill.
    static func backgroundColor(_ src: Bitmap) -> RGBA {
        var acc = RGBA(0, 0, 0, 0)
        for (x, y) in [(190, 190), (834, 190), (190, 834), (834, 834)] {
            let c = src.color(x: x, y: y)
            acc = RGBA(acc.r + c.r * c.a, acc.g + c.g * c.a, acc.b + c.b * c.a, acc.a + c.a)
        }
        guard acc.a > 0 else { return RGBA(0.5, 0.5, 0.5) }
        return RGBA(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a)
    }

    /// ictool flattens the Clear renditions onto a neutral gray backdrop (the system composites the real
    /// wallpaper live), which makes them read as an opaque gray plate. This keys the backdrop out again:
    /// the plate's own gray becomes a faint layer, everything brighter (glyph, specular rim) becomes `ink`
    /// with matching opacity, and everything darker (Apple's shadows) becomes translucent black.
    static func seeThrough(_ img: Bitmap, ink: RGBA, dark: Bool) -> Bitmap {
        let s = img.width
        // Plate gray: median luminance on a ring just inside the edge, away from the glyph.
        var ring: [Double] = []
        let inset = Double(s) * 0.075
        for i in 0..<64 {
            let t = Double(i) / 64 * 2 * .pi
            let x = Int(Double(s) / 2 + cos(t) * (Double(s) / 2 - inset))
            let y = Int(Double(s) / 2 + sin(t) * (Double(s) / 2 - inset))
            let c = img.color(x: x, y: y)
            if c.a > 0.9 { ring.append(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) }
        }
        ring.sort()
        let plate = ring.isEmpty ? (dark ? 0.2 : 0.5) : ring[ring.count / 2]
        // Brightest structure (glyph) for the gain.
        var lum: [Double] = []
        for y in stride(from: 0, to: s, by: 3) { for x in stride(from: 0, to: s, by: 3) {
            let c = img.color(x: x, y: y)
            if c.a > 0.9 { lum.append(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) }
        }}
        lum.sort()
        let top = lum.isEmpty ? 1 : lum[min(lum.count - 1, Int(Double(lum.count) * 0.97))]
        let span = max(0.12, top - plate)
        let base = dark ? 0.42 : 0.10  // Plate opacity: faint frost (light) or smoked glass (dark).
        var out = Bitmap(width: s, height: s)
        for i in stride(from: 0, to: img.pixels.count, by: 4) {
            let a0 = Double(img.pixels[i + 3]) / 255
            guard a0 > 0 else { continue }
            let r = Double(img.pixels[i]) / 255 / a0, g = Double(img.pixels[i + 1]) / 255 / a0, b = Double(img.pixels[i + 2]) / 255 / a0
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            var color: RGBA, alpha: Double
            if l >= plate {
                let t = min(1, (l - plate) / span)
                let u = pow(t, 0.8)
                if dark {
                    // Smoked plate fading into the ink as it brightens.
                    color = RGBA(0.02, 0.02, 0.04).mixed(with: ink, u)
                    alpha = base + (0.96 - base) * u
                } else {
                    color = ink
                    alpha = base + (0.96 - base) * u
                }
            } else {
                // Darker than the plate: Apple's shadows and glyph cut-outs, kept as translucent black.
                let t = min(1, (plate - l) / max(0.08, plate))
                color = RGBA(0, 0, 0)
                alpha = dark ? base + (0.75 - base) * t : base * (1 - t) + 0.30 * t
                if !dark && t < 0.25 { color = ink; alpha = base * (1 - t * 4) + 0.06 * t * 4 }
            }
            alpha *= a0
            out.pixels[i] = UInt8((color.r * alpha * 255).rounded())
            out.pixels[i + 1] = UInt8((color.g * alpha * 255).rounded())
            out.pixels[i + 2] = UInt8((color.b * alpha * 255).rounded())
            out.pixels[i + 3] = UInt8((alpha * 255).rounded())
        }
        return out
    }

    /// Centers a full-bleed body on the 1024pt macOS grid (824pt body, 100pt margins) with a soft shadow.
    static func placeOnGrid(_ body: Bitmap, size: Int) -> Bitmap {
        var out = Bitmap(width: size, height: size)
        let k = CGFloat(size) / 1024
        let rect = IconRenderer.bodyRect(size: size)
        let img = body.makeCGImage()
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 20 * k, color: RGBA(0, 0, 0, 0.18).cgColor)
            ctx.draw(img, in: rect)
        }
        return out
    }
}
