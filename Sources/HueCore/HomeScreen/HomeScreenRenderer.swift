import Foundation
import CoreGraphics
import CoreImage
import CoreText
import AppKit

/// Draws a Home Screen into one picture: background, glass panels and tiles, icons and labels.
public enum HomeScreenRenderer {
    public struct Options: Sendable {
        /// Draws the clock and date text into the picture. Off for the real desktop picture, where the link layer
        /// draws the time live (a clock baked into a wallpaper would stand still).
        public var liveText = true
        /// Outlines every hotspot in red, to check that the clickable areas match the drawn icons.
        public var debugHotspots = false
        /// The moment shown by clock and date tiles.
        public var now = Date()
        public var locale = Locale.current
        public init(liveText: Bool = true, debugHotspots: Bool = false, now: Date = Date(), locale: Locale = .current) {
            self.liveText = liveText; self.debugHotspots = debugHotspots; self.now = now; self.locale = locale
        }
    }

    public struct Result {
        public var image: CGImage
        public var geometry: HomeScreenGeometry
        /// Where each icon image was actually drawn (pixels, top-left origin), in drawing order.
        public var drawnIcons: [(app: String, rect: CGRect)]
    }

    /// Supplies the icon image for an app path at a pixel size.
    public typealias IconProvider = (_ app: String, _ pixels: Int) -> CGImage?
    /// Supplies the name shown under an icon.
    public typealias NameProvider = (_ app: String) -> String

    public static func render(_ layout: HomeScreenLayout, width: Int, height: Int, scale: Double,
                              icons: IconProvider? = nil, names: NameProvider? = nil, options: Options = Options()) -> Result {
        let geometry = HomeScreenGeometry(layout: layout, width: width, height: height, scale: scale)
        let iconFor = icons ?? defaultIcons(style: layout.iconStyle, color: layout.iconColor)
        let nameFor = names ?? appName
        var bmp = Bitmap(width: width, height: height)
        var drawn: [(String, CGRect)] = []
        let H = CGFloat(height)
        // Geometry is top-left; CG draws bottom-left.
        func cg(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height) }

        bmp.withContext { ctx in
            ctx.interpolationQuality = .high
            drawBackground(layout.background, in: ctx, width: width, height: height)
            let needsGlass = !geometry.panels.isEmpty || !geometry.tiles.isEmpty
            let frosted = needsGlass ? ctx.makeImage().flatMap { frost($0, radius: 26 * scale) } : nil

            for panel in geometry.panels {
                drawGlass(cg(panel.rect), radius: panel.cornerRadius, frosted: frosted, in: ctx, scale: scale,
                          canvas: CGRect(x: 0, y: 0, width: width, height: height), strength: panel.dock ? 1.15 : 1)
            }
            for tile in geometry.tiles {
                drawGlass(cg(tile.rect), radius: tile.cornerRadius, frosted: frosted, in: ctx, scale: scale,
                          canvas: CGRect(x: 0, y: 0, width: width, height: height), strength: 1)
                if options.liveText { drawTileText(tile, in: ctx, canvasHeight: H, options: options) }
            }
            let iconPx = Int(geometry.icons.first?.icon.width ?? 0)
            var cache: [String: CGImage] = [:]
            for item in geometry.icons {
                guard let img = cache[item.app] ?? iconFor(item.app, iconPx) else { continue }
                cache[item.app] = img
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -2 * scale), blur: 7 * scale, color: RGBA(0, 0, 0, 0.28).cgColor)
                ctx.draw(img, in: cg(item.icon))
                ctx.restoreGState()
                drawn.append((item.app, item.icon))
                if let label = item.label {
                    drawLabel(nameFor(item.app), in: cg(label), fontSize: geometry.labelFontSize, ctx: ctx, scale: scale)
                }
            }
            if options.debugHotspots {
                for item in geometry.icons {
                    ctx.setFillColor(RGBA(1, 0, 0, 0.16).cgColor); ctx.fill(cg(item.hotspot))
                    ctx.setStrokeColor(RGBA(1, 0.1, 0.1, 1).cgColor); ctx.setLineWidth(max(2, scale))
                    ctx.stroke(cg(item.hotspot).insetBy(dx: max(1, scale / 2), dy: max(1, scale / 2)))
                }
            }
        }
        return Result(image: bmp.makeCGImage(), geometry: geometry, drawnIcons: drawn)
    }

    // MARK: Icons and names

    /// The apps' icons as Finder shows them, restyled with a Hue style unless `style` is `.original`.
    public static func defaultIcons(style: IconStyle, color: RGBA) -> IconProvider {
        let store = style == .original ? nil : IconStore()
        return { app, pixels in
            let size = max(64, pixels)
            // /Applications/Safari.app is a symlink on recent macOS; its own icon would carry the alias arrow.
            let app = URL(fileURLWithPath: app).resolvingSymlinksInPath().path
            if let store {
                let src = IconApplier.sourceIcon(for: app, store: store)
                // A flat, nearly one-color icon (e.g. the generic app icon) would become an empty glass plate:
                // keep its original look instead.
                if style.usesPlate, case let q = GlassQuality.assess(src), q.isLow, q.colorVariance < 0.01 {
                    return NSWorkspace.shared.icon(forFile: app).squareCGImage(size: size)
                }
                var s = IconSettings(style: style, primary: color)
                if style == .tinted { s.primary = Theme.tintedColor }
                return IconRenderer.render(src, settings: s, size: max(256, size))
            }
            guard FileManager.default.fileExists(atPath: app) else { return nil }
            return NSWorkspace.shared.icon(forFile: app).squareCGImage(size: size)
        }
    }

    /// The app's display name without ".app".
    public static func appName(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    // MARK: Background

    static func drawBackground(_ bg: HomeBackground, in ctx: CGContext, width: Int, height: Int) {
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(bg.color.cgColor); ctx.fill(rect)
        switch bg.kind {
        case .color:
            break
        case .gradient:
            ctx.drawLinearGradient(IconRenderer.gradient([(0, bg.color), (1, bg.color2)]),
                                   start: CGPoint(x: 0, y: rect.height), end: CGPoint(x: rect.width * 0.35, y: 0),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // A soft light from the top so glass icons have something to catch.
            let glow = CGGradient(colorsSpace: Bitmap.colorSpace, colors: [bg.color.mixed(with: .white, 0.35).withAlpha(0.45).cgColor,
                                                                          bg.color.withAlpha(0).cgColor] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(glow, startCenter: CGPoint(x: rect.width * 0.72, y: rect.height * 0.92), startRadius: 0,
                                   endCenter: CGPoint(x: rect.width * 0.72, y: rect.height * 0.92), endRadius: rect.width * 0.55, options: [])
        case .photo:
            guard let path = bg.photo, let img = loadImage(path) else { break }
            ctx.draw(img, in: fill(CGSize(width: img.width, height: img.height), into: rect))
        }
    }

    /// `size` scaled to cover `rect` completely, centered (the overflow is cut off).
    public static func fill(_ size: CGSize, into rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let k = max(rect.width / size.width, rect.height / size.height)
        let w = size.width * k, h = size.height * k
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    static func loadImage(_ path: String) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    // MARK: Glass

    static let ci = CIContext(options: [.workingColorSpace: Bitmap.colorSpace, .outputColorSpace: Bitmap.colorSpace])

    static func frost(_ image: CGImage, radius: Double) -> CGImage? {
        let input = CIImage(cgImage: image)
        let out = input.clampedToExtent().applyingGaussianBlur(sigma: radius)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputBrightnessKey: 0.02])
            .cropped(to: input.extent)
        return ci.createCGImage(out, from: input.extent)
    }

    /// A frosted glass panel: blurred picture, a light veil, a top sheen and a thin bright rim.
    static func drawGlass(_ rect: CGRect, radius: CGFloat, frosted: CGImage?, in ctx: CGContext, scale: Double, canvas: CGRect, strength: Double) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 34 * scale, color: RGBA(0, 0, 0, 0.28).cgColor)
        ctx.addPath(path); ctx.setFillColor(RGBA(0, 0, 0, 0.2).cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        if let frosted { ctx.draw(frosted, in: canvas) }
        ctx.setFillColor(RGBA(1, 1, 1, 0.13 * strength).cgColor); ctx.fill(rect)
        ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(1, 1, 1, 0.16 * strength)), (0.5, RGBA(1, 1, 1, 0.02)), (1, RGBA(1, 1, 1, 0))]),
                               start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
        ctx.restoreGState()

        ctx.saveGState()
        let lw = max(1, scale)
        let rim = CGPath(roundedRect: rect.insetBy(dx: lw / 2, dy: lw / 2), cornerWidth: radius - lw / 2, cornerHeight: radius - lw / 2, transform: nil)
        ctx.addPath(rim); ctx.setLineWidth(lw); ctx.replacePathWithStrokedPath(); ctx.clip()
        ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(1, 1, 1, 0.55)), (0.45, RGBA(1, 1, 1, 0.14)), (1, RGBA(1, 1, 1, 0.3))]),
                               start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
        ctx.restoreGState()
    }

    // MARK: Text

    static func drawLabel(_ text: String, in rect: CGRect, fontSize: CGFloat, ctx: CGContext, scale: Double) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let full = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
        let line = CTLineCreateTruncatedLine(full, Double(rect.width), .end, token) ?? full
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1 * scale), blur: 4 * scale, color: RGBA(0, 0, 0, 0.6).cgColor)
        // Baseline so the cap height sits in the top part of the label box.
        ctx.textPosition = CGPoint(x: (rect.midX - CGFloat(w) / 2).rounded(), y: (rect.maxY - font.ascender).rounded())
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// The texts a tile shows at `now`: a big line and a small line (either may be empty).
    public static func tileTexts(_ kind: HomeTile.Kind, now: Date, locale: Locale) -> (big: String, small: String) {
        let f = DateFormatter(); f.locale = locale
        switch kind {
        case .clock:
            f.setLocalizedDateFormatFromTemplate("jmm"); let time = f.string(from: now)
            f.setLocalizedDateFormatFromTemplate("EEEEMMMMd"); return (time, f.string(from: now))
        case .date:
            f.setLocalizedDateFormatFromTemplate("EEEEMMMMd"); return ("", f.string(from: now))
        }
    }

    /// Font sizes and positions of a tile's text, in pixels relative to the tile's top-left corner (shared with
    /// the link layer, which draws the same text live).
    public static func tileTextLayout(_ tile: HomeScreenGeometry.Tile) -> (bigSize: CGFloat, smallSize: CGFloat, inset: CGFloat, centered: Bool) {
        let h = tile.rect.height
        switch tile.tile.kind {
        case .clock: return ((h * 0.44).rounded(), (h * 0.135).rounded(), (h * 0.16).rounded(), false)
        case .date: return (0, (h * 0.34).rounded(), (h * 0.2).rounded(), true)
        }
    }

    static func drawTileText(_ tile: HomeScreenGeometry.Tile, in ctx: CGContext, canvasHeight H: CGFloat, options: Options) {
        let texts = tileTexts(tile.tile.kind, now: options.now, locale: options.locale)
        let l = tileTextLayout(tile)
        let r = tile.rect
        func line(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: Double) -> (CTLine, NSFont) {
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 1, alpha: alpha)]
            let full = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
            return (CTLineCreateTruncatedLine(full, Double(r.width - 2 * l.inset), .end, token) ?? full, font)
        }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 6, color: RGBA(0, 0, 0, 0.25).cgColor)
        if l.centered {
            let (ln, font) = line(texts.small, size: l.smallSize, weight: .semibold, alpha: 0.95)
            let w = CTLineGetTypographicBounds(ln, nil, nil, nil)
            let capMid = (font.capHeight / 2)
            ctx.textPosition = CGPoint(x: (r.midX - CGFloat(w) / 2).rounded(), y: (H - r.midY - capMid).rounded())
            CTLineDraw(ln, ctx)
        } else {
            let (big, bf) = line(texts.big, size: l.bigSize, weight: .light, alpha: 1)
            let (small, _) = line(texts.small, size: l.smallSize, weight: .medium, alpha: 0.85)
            // Big time near the top, date along the bottom edge.
            ctx.textPosition = CGPoint(x: r.minX + l.inset, y: (H - r.minY - l.inset - bf.ascender).rounded())
            CTLineDraw(big, ctx)
            ctx.textPosition = CGPoint(x: r.minX + l.inset, y: (H - r.maxY + l.inset).rounded())
            CTLineDraw(small, ctx)
        }
        ctx.restoreGState()
    }
}
