import Foundation
import CoreGraphics
import CoreImage
import Vision

/// Renders restyled app icons. Everything is laid out on Apple's 1024pt macOS icon grid
/// (an 824pt squircle body inset by 100pt) and scaled to the requested size.
public enum IconRenderer {

    // MARK: Public API

    public static func render(_ source: CGImage, settings: IconSettings, size: Int = 1024) -> CGImage {
        renderBitmap(source, settings: settings, size: size).makeCGImage()
    }

    /// Which renderer draws the Liquid Glass styles (Clear, Clear Dark, Tinted, Dark).
    public enum Engine: String, Sendable { case apple, hue }

    /// `.apple` uses Apple's Icon Composer when it is installed and falls back to Hue's renderer otherwise.
    /// Off by default: Hue draws everything itself unless the user opts in (Settings › Liquid Glass rendering).
    nonisolated(unsafe) public static var engine: Engine = .hue

    /// The user's choice (Settings › Liquid Glass rendering), shared by the app and its background helper.
    public static let enginePreferenceKey = "useAppleRenderer"  // 1.0 used "useIconComposer" (default on); 1.1 starts off.

    public static func loadEnginePreference(_ defaults: UserDefaults = .standard) {
        engine = (defaults.object(forKey: enginePreferenceKey) as? Bool ?? false) ? .apple : .hue
    }

    /// The engine that will actually draw `style` on this machine.
    public static func effectiveEngine(for style: IconStyle) -> Engine {
        engine == .apple && IconComposer.isAvailable && [.clear, .clearDark, .tinted, .dark].contains(style) ? .apple : .hue
    }

    public static func renderBitmap(_ source: CGImage, settings: IconSettings, size: Int = 1024) -> Bitmap {
        // An imported image replaces the app's icon as the starting point; the style then applies as usual.
        var source = source
        if let custom = settings.custom, let image = CustomImageStore.shared.image(named: custom.file) {
            source = CustomImageComposer.compose(image, custom: custom, size: max(size, 512))
        }
        // Apple's renderer knows nothing about tuning, materials or mosaics: those are always drawn by Hue.
        let hueOnly = settings.tuning != nil || (settings.material ?? .frosted) != .frosted || settings.mosaic != nil
        if !hueOnly, effectiveEngine(for: settings.style) == .apple, let apple = IconComposer.render(source, settings: settings, size: size) {
            return apple
        }
        var bmp = Bitmap(cgImage: source, width: size, height: size)
        if let m = settings.mosaic, let photo = CustomImageStore.shared.image(named: m.file),
           let slice = Mosaic.slice(photo, index: m.index, count: m.count) {
            return liquid(source: bmp, mode: .clearLight, color: .white, tuning: settings.tuning, plateImage: slice)
        }
        let material = GlassMaterial.supports(settings.style) ? (settings.material ?? .frosted) : .frosted
        let photo = material == .photo ? settings.materialPhoto.flatMap { CustomImageStore.shared.image(named: $0) } : nil
        switch settings.style {
        case .original:
            break
        case .monochrome:
            gradientMap(&bmp, stops: [(0, RGBA(0.06, 0.06, 0.07)), (0.5, RGBA(0.52, 0.52, 0.54)), (1, RGBA(0.97, 0.97, 0.97))])
        case .tint:
            let c = settings.primary
            gradientMap(&bmp, stops: [(0, c.scaled(0.18)), (0.55, c), (1, c.mixed(with: .white, 0.85))])
        case .duotone:
            gradientMap(&bmp, stops: [(0, settings.primary), (1, settings.secondary)])
        case .glass:
            bmp = metal(source: bmp, tint: settings.primary, tuning: settings.tuning)
        case .clear:
            bmp = liquid(source: bmp, mode: .clearLight, color: settings.primary, tuning: settings.tuning, material: material, photo: photo)
        case .clearDark:
            bmp = liquid(source: bmp, mode: .clearDark, color: settings.primary, tuning: settings.tuning, material: material, photo: photo)
        case .tinted:
            bmp = liquid(source: bmp, mode: .tinted, color: settings.primary, tuning: settings.tuning, material: material, photo: photo)
        case .dark:
            bmp = liquid(source: bmp, mode: .dark, color: settings.primary, tuning: settings.tuning)
        }
        return bmp
    }

    /// The macOS icon body shape (a superellipse approximation of Apple's continuous-corner squircle).
    public static func squirclePath(in rect: CGRect, exponent n: Double = 5.0, samples: Int = 360) -> CGPath {
        let path = CGMutablePath()
        let cx = rect.midX, cy = rect.midY, rx = rect.width / 2, ry = rect.height / 2
        for i in 0..<samples {
            let t = Double(i) / Double(samples) * 2 * .pi
            let c = cos(t), s = sin(t)
            let x = cx + rx * copysign(pow(abs(c), 2 / n), c)
            let y = cy + ry * copysign(pow(abs(s), 2 / n), s)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        path.closeSubpath()
        return path
    }

    public static func bodyRect(size: Int) -> CGRect {
        let k = Double(size) / 1024
        return CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    }

    /// Circular-mean hue (0...1) of the saturated pixels, or nil for grayscale icons.
    public static func dominantHue(_ source: CGImage) -> Double? {
        let bmp = Bitmap(cgImage: source, width: 64, height: 64)
        var sx = 0.0, sy = 0.0, wsum = 0.0
        for y in 0..<64 { for x in 0..<64 {
            let c = bmp.color(x: x, y: y)
            guard c.a > 0.5 else { continue }
            let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            guard sat > 0.2, mx > 0.15 else { continue }
            var h: Double
            let d = mx - mn
            if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = 2 + (c.b - c.r) / d } else { h = 4 + (c.r - c.g) / d }
            h = (h / 6).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
            let w = sat * mx
            sx += cos(h * 2 * .pi) * w; sy += sin(h * 2 * .pi) * w; wsum += w
        }}
        guard wsum > 8 else { return nil }
        var h = atan2(sy, sx) / (2 * .pi); if h < 0 { h += 1 }
        return h
    }

    // MARK: Gradient map (tint / mono / duotone)

    /// Maps each pixel's luminance through a color ramp. Alpha is left untouched.
    static func gradientMap(_ bmp: inout Bitmap, stops: [(Double, RGBA)]) {
        // 256-entry lookup table indexed by integer luminance.
        var lut = [(Double, Double, Double)](repeating: (0, 0, 0), count: 256)
        for i in 0..<256 {
            let t = Double(i) / 255
            var c = stops.last!.1
            for j in 0..<(stops.count - 1) where t <= stops[j + 1].0 {
                let (t0, c0) = stops[j], (t1, c1) = stops[j + 1]
                c = c0.mixed(with: c1, t1 > t0 ? (t - t0) / (t1 - t0) : 0)
                break
            }
            if t < stops[0].0 { c = stops[0].1 }
            lut[i] = (min(max(c.r, 0), 1), min(max(c.g, 0), 1), min(max(c.b, 0), 1))
        }
        bmp.pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            while i < p.count {
                let a = Int(p[i + 3])
                if a > 0 {
                    // Unpremultiply, then Rec.709 luma in integer math (weights sum to 256).
                    let r = min(255, Int(p[i]) * 255 / a), g = min(255, Int(p[i + 1]) * 255 / a), b = min(255, Int(p[i + 2]) * 255 / a)
                    let l = (54 * r + 183 * g + 19 * b) >> 8
                    let c = lut[l]
                    let af = Double(a)
                    p[i] = UInt8((c.0 * af).rounded())
                    p[i + 1] = UInt8((c.1 * af).rounded())
                    p[i + 2] = UInt8((c.2 * af).rounded())
                }
                i += 4
            }
        }
    }

    // MARK: Glass

    /// The separated glyph and the method used (for debugging and docs).
    public static func glyphPreview(_ source: CGImage, size: Int = 1024, tuning: GlyphTuning? = nil) -> (CGImage, String) {
        let (g, kind) = extractGlyph(Bitmap(cgImage: source, width: size, height: size), tuning: tuning)
        return (g.makeCGImage(), "\(kind)")
    }

    static let ciContext = CIContext(options: [
        .useSoftwareRenderer: true,
        .workingColorSpace: Bitmap.colorSpace,
        .outputColorSpace: Bitmap.colorSpace,
        .cacheIntermediates: false,
    ])

    /// How the glyph was obtained: color separation from a flat background, Vision foreground
    /// segmentation, the icon's own alpha shape, or none (the whole icon is inset as the "glyph").
    /// `.tuned`: separated with a recipe's or the user's tuning.
    enum GlyphKind { case extracted, segmented, shaped, inset, tuned }

    /// Vision segmentation is used when the background is too busy for color separation.
    /// Tests turn it off to stay independent of the machine's Vision models.
    nonisolated(unsafe) public static var useVision = true

    /// Separates the foreground glyph from a full-bleed icon background.
    static func extractGlyph(_ src: Bitmap, vision: Bool = useVision, tuning: GlyphTuning? = nil) -> (Bitmap, GlyphKind) {
        guard let t = tuning, !t.isDefault else {
            let (glyph, kind) = colorSeparatedGlyph(src)
            guard kind == .inset, vision, let v = visionGlyph(src) else { return (glyph, kind) }
            return (v, .segmented)
        }
        var glyph: Bitmap, kind: GlyphKind
        switch t.effectiveSource {
        case .auto:
            (glyph, kind) = colorSeparatedGlyph(src, solid: Float(t.effectiveThreshold), insetFraction: t.effectiveInset)
            if kind == .inset, vision, let v = visionGlyph(src) { (glyph, kind) = (v, .segmented) }
            if kind == .extracted { kind = .tuned }
            if t.isInverted && kind != .inset { glyph = invertedGlyph(src, glyph: glyph, insetFraction: t.effectiveInset) }
        case .color:
            glyph = colorGlyph(src, color: RGBA(hex: t.color ?? "#ffffff"), tolerance: t.effectiveTolerance,
                               invert: t.isInverted, insetFraction: t.effectiveInset)
            kind = .tuned
        case .luminance:
            glyph = luminanceGlyph(src, invert: t.invert, insetFraction: t.inset != nil ? t.effectiveInset : nil)
            kind = .tuned
        case .alpha:
            glyph = src; kind = .shaped
        }
        if let r = t.region {
            maskRegion(&glyph, r)
            if kind != .inset { glyph = recentered(glyph) }
        }
        if kind == .tuned && coverage(glyph) < 0.002 { return (src, .inset) }  // The tuning found nothing.
        return (glyph, kind)
    }

    /// The body inside the inset, minus the separated glyph: for icons whose "glyph" is the background shape.
    static func invertedGlyph(_ src: Bitmap, glyph: Bitmap, insetFraction: Double) -> Bitmap {
        let s = src.width
        let room = insideMask(size: s, insetFraction: insetFraction)
        var out = Bitmap(width: s, height: s)
        for i in stride(from: 0, to: src.pixels.count, by: 4) where room.pixels[i + 3] > 0 && src.pixels[i + 3] > 0 {
            let m = Double(room.pixels[i + 3]) / 255 * (1 - Double(glyph.pixels[i + 3]) / 255)
            for c in 0..<4 { out.pixels[i + c] = UInt8((Double(src.pixels[i + c]) * m).rounded()) }
        }
        return out
    }

    /// Pixels close to `color` (soft edges), or everything else with `invert`.
    static func colorGlyph(_ src: Bitmap, color: RGBA, tolerance: Double, invert: Bool, insetFraction: Double) -> Bitmap {
        let s = src.width
        let room = insideMask(size: s, insetFraction: insetFraction)
        var out = Bitmap(width: s, height: s)
        let lo = tolerance * 0.6, hi = tolerance * 1.4
        for y in 0..<s { for x in 0..<s {
            let i = (y * s + x) * 4
            guard room.pixels[i + 3] > 0, src.pixels[i + 3] > 0 else { continue }
            let c = src.color(x: x, y: y)
            let d = max(abs(c.r - color.r), abs(c.g - color.g), abs(c.b - color.b))
            let u = min(max((d - lo) / (hi - lo), 0), 1)
            var m = 1 - u * u * (3 - 2 * u)
            if invert { m = 1 - m }
            m *= Double(room.pixels[i + 3]) / 255
            guard m > 0.004 else { continue }
            for ch in 0..<4 { out.pixels[i + ch] = UInt8((Double(src.pixels[i + ch]) * m).rounded()) }
        }}
        return out
    }

    /// Clears everything outside `region` (unit coordinates, top-left origin).
    static func maskRegion(_ bmp: inout Bitmap, _ r: GlyphTuning.Region) {
        let w = bmp.width, h = bmp.height
        let x0 = Int((r.x * Double(w)).rounded()), y0 = Int((r.y * Double(h)).rounded())
        let x1 = Int(((r.x + r.width) * Double(w)).rounded()), y1 = Int(((r.y + r.height) * Double(h)).rounded())
        for y in 0..<h { for x in 0..<w where x < x0 || x >= x1 || y < y0 || y >= y1 {
            let i = (y * w + x) * 4
            bmp.pixels[i] = 0; bmp.pixels[i + 1] = 0; bmp.pixels[i + 2] = 0; bmp.pixels[i + 3] = 0
        }}
    }

    /// Moves and scales a glyph so its bounding box sits centered in the middle 56% of the canvas (for regions
    /// that pick a mark from a corner of the icon).
    static func recentered(_ glyph: Bitmap) -> Bitmap {
        let w = glyph.width, h = glyph.height
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where glyph.pixels[(y * w + x) * 4 + 3] > 8 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }}
        guard maxX > minX, maxY > minY else { return glyph }
        let bw = CGFloat(maxX - minX + 1), bh = CGFloat(maxY - minY + 1)
        let box = CGFloat(w) * 0.56
        let k = min(box / bw, box / bh)
        guard let part = glyph.makeCGImage().cropping(to: CGRect(x: minX, y: minY, width: Int(bw), height: Int(bh))) else { return glyph }
        var out = Bitmap(width: w, height: h)
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(part, in: CGRect(x: (CGFloat(w) - bw * k) / 2, y: (CGFloat(h) - bh * k) / 2, width: bw * k, height: bh * k))
        }
        return out
    }

    /// Coverage of the icon body inset by `insetFraction` of its side.
    static func insideMask(size s: Int, insetFraction: Double) -> Bitmap {
        let body = bodyRect(size: s)
        let d = body.width * insetFraction
        var inside = Bitmap(width: s, height: s)
        inside.withContext { ctx in
            ctx.addPath(squirclePath(in: body.insetBy(dx: d, dy: d)))
            ctx.setFillColor(RGBA.white.cgColor); ctx.fillPath()
        }
        return inside
    }

    /// Color separation: models the background as a bilinear gradient sampled near the body's corners and
    /// keeps pixels that differ from it. Edge pixels are decontaminated (background color removed) so glyphs
    /// have clean anti-aliased edges instead of a halo of the old background.
    static func colorSeparatedGlyph(_ src: Bitmap, solid: Float = 0.28, insetFraction: Double = GlyphTuning.defaultInset) -> (Bitmap, GlyphKind) {
        let s = src.width
        let k = Double(s) / 1024
        func avg(_ px: Double, _ py: Double) -> RGBA {
            var acc = RGBA(0, 0, 0, 0); var n = 0.0
            let r = max(1, Int(6 * k))
            for dy in stride(from: -r, through: r, by: max(1, r / 2)) { for dx in stride(from: -r, through: r, by: max(1, r / 2)) {
                let c = src.color(x: min(s - 1, max(0, Int(px * k) + dx)), y: min(s - 1, max(0, Int(py * k) + dy)))
                acc = RGBA(acc.r + c.r * c.a, acc.g + c.g * c.a, acc.b + c.b * c.a, acc.a + c.a); n += 1
            }}
            guard acc.a > 0 else { return RGBA(0, 0, 0, 0) }
            return RGBA(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a, acc.a / n)
        }
        // Corners just inside the squircle body (pixel coords, top-left origin).
        let lo = 180.0, hi = 844.0
        let tl = avg(lo, lo), tr = avg(hi, lo), bl = avg(lo, hi), br = avg(hi, hi)
        let mids = [avg(512, 150), avg(512, 874), avg(150, 512), avg(874, 512)]
        if ([tl, tr, bl, br] + mids).contains(where: { $0.a < 0.9 }) {
            return (src, .shaped)  // Not a full-bleed icon: the alpha already defines the glyph.
        }
        func bg(_ u: Double, _ v: Double) -> RGBA {
            let u = min(max(u, 0), 1), v = min(max(v, 0), 1)
            return tl.mixed(with: tr, u).mixed(with: bl.mixed(with: br, u), v)
        }
        func dist(_ a: RGBA, _ b: RGBA) -> Double { max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }
        let predicted = [bg(0.5, -0.045), bg(0.5, 1.045), bg(-0.045, 0.5), bg(1.045, 0.5)]
        let residual = zip(mids, predicted).map { dist($0, $1) }.max() ?? 1
        if residual > 0.12 { return (src, .inset) }  // Background is too busy to separate by color.

        // Pass 1: distance of every pixel from the modeled background.
        let span = (hi - lo) * k, base = lo * k
        var dmap = [Float](repeating: 0, count: s * s)
        var bgs = [RGBA](repeating: RGBA(0, 0, 0, 0), count: s * s)
        for y in 0..<s {
            let v = (Double(y) - base) / span
            for x in 0..<s where src.pixels[(y * s + x) * 4 + 3] > 0 {
                let b = bg((Double(x) - base) / span, v)
                bgs[y * s + x] = b
                dmap[y * s + x] = Float(dist(src.color(x: x, y: y), b))
            }
        }
        // Pass 2: solid glyph pixels are kept as is. Edge pixels are matted against the most glyph-like
        // neighbor: alpha is the projection of (pixel - bg) onto (neighbor - bg), and the color is the
        // neighbor's, so anti-aliased edges carry no halo of the old background.
        let faint: Float = 0.03
        let r = max(2, Int((4 * k).rounded()))
        // Local maximum of the distance (separable dilation), with the position of the maximum.
        var rowMax = [Float](repeating: 0, count: s * s), rowArg = [Int32](repeating: 0, count: s * s)
        for y in 0..<s {
            for x in 0..<s {
                var best: Float = -1, bx = x
                for xx in max(0, x - r)...min(s - 1, x + r) where dmap[y * s + xx] > best { best = dmap[y * s + xx]; bx = xx }
                rowMax[y * s + x] = best; rowArg[y * s + x] = Int32(bx)
            }
        }
        // The body's own rim (edge highlights, anti-aliasing against transparency) is not glyph: only look
        // inside a slightly inset squircle.
        let inside = insideMask(size: s, insetFraction: insetFraction)
        var out = Bitmap(width: s, height: s)
        for y in 0..<s {
            for x in 0..<s {
                let i = (y * s + x) * 4
                let a = src.pixels[i + 3]
                let d = dmap[y * s + x]
                let room = inside.pixels[i + 3]
                guard a > 0, d > faint, room > 0 else { continue }
                var best: Float = -1, bx = x, by = y
                for yy in max(0, y - r)...min(s - 1, y + r) where rowMax[yy * s + x] > best {
                    best = rowMax[yy * s + x]; by = yy; bx = Int(rowArg[yy * s + x])
                }
                guard best >= solid else { continue }  // Background texture, not part of a glyph.
                let c = src.color(x: x, y: y)
                var f = c, m = 1.0
                if d < best * 0.9 {
                    // Edge pixel: matte it against the most glyph-like neighbor.
                    let b = bgs[y * s + x]
                    f = src.color(x: bx, y: by)
                    let fr = f.r - b.r, fg = f.g - b.g, fb = f.b - b.b
                    let len2 = fr * fr + fg * fg + fb * fb
                    guard len2 > 1e-6 else { continue }
                    let t = min(max(((c.r - b.r) * fr + (c.g - b.g) * fg + (c.b - b.b) * fb) / len2, 0), 1)
                    // Only a true mix of background and glyph is matted; anything else (e.g. purple next to
                    // orange, or a highlight rim) keeps its own color.
                    let err = max(abs(b.r + fr * t - c.r), abs(b.g + fg * t - c.g), abs(b.b + fb * t - c.b))
                    if err < 0.1 {
                        guard t > 0.02 else { continue }
                        m = t
                    } else {
                        // Not a clean two-color mix: fall back to a soft ramp on the distance.
                        let u = Double(min(max((d - 0.10) / 0.18, 0), 1))
                        m = u * u * (3 - 2 * u)
                        f = c
                        guard m > 0 else { continue }
                    }
                }
                let na = Double(a) * m * Double(room) / 255
                out.pixels[i] = UInt8((f.r * na).rounded())
                out.pixels[i + 1] = UInt8((f.g * na).rounded())
                out.pixels[i + 2] = UInt8((f.b * na).rounded())
                out.pixels[i + 3] = UInt8(na.rounded())
            }
        }
        // A glyph that covers almost nothing (or almost everything) means separation failed.
        let ratio = coverage(out)
        if ratio < 0.01 || ratio > 0.5 { return (src, .inset) }
        return (out, .extracted)
    }

    /// Fraction of pixels that are mostly opaque (sampled).
    static func coverage(_ bmp: Bitmap) -> Double {
        var covered = 0, total = 0
        for i in stride(from: 3, to: bmp.pixels.count, by: 4 * 7) {
            total += 1
            if bmp.pixels[i] > 128 { covered += 1 }
        }
        return total > 0 ? Double(covered) / Double(total) : 0
    }

    /// Vision foreground segmentation on the icon's interior. Cropping away the squircle edge makes the
    /// background plate fill the frame, so Vision picks the glyph rather than the whole icon.
    static func visionGlyph(_ src: Bitmap) -> Bitmap? {
        let s = src.width
        let k = Double(s) / 1024
        let crop = CGRect(x: 150 * k, y: 150 * k, width: 724 * k, height: 724 * k).integral
        guard let cg = src.makeCGImage().cropping(to: crop) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([request])) != nil, let obs = request.results?.first, !obs.allInstances.isEmpty,
              let mask = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler),
              CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask), rb = CVPixelBufferGetBytesPerRow(mask)
        guard w == cg.width, h == cg.height else { return nil }

        var out = Bitmap(width: s, height: s)
        var on = 0, edgeOn = 0, edgeTotal = 0
        let ox = Int(crop.minX), oy = Int(crop.minY)
        for y in 0..<h {
            let row = base.advanced(by: y * rb).assumingMemoryBound(to: Float32.self)
            for x in 0..<w {
                let m = Double(min(max(row[x], 0), 1))
                let isEdge = x < 3 || y < 3 || x >= w - 3 || y >= h - 3
                if isEdge { edgeTotal += 1; if m > 0.5 { edgeOn += 1 } }
                guard m > 0.004 else { continue }
                if m > 0.5 { on += 1 }
                let i = ((oy + y) * s + ox + x) * 4
                for c in 0..<4 { out.pixels[i + c] = UInt8((Double(src.pixels[i + c]) * m).rounded()) }
            }
        }
        // Reject when Vision grabbed the whole plate (touches the frame) or almost nothing.
        let ratio = Double(on) / Double(w * h)
        let edgeRatio = edgeTotal > 0 ? Double(edgeOn) / Double(edgeTotal) : 1
        if ratio < 0.03 || ratio > 0.72 || edgeRatio > 0.25 { return nil }
        return out
    }

    static func frosted(_ src: Bitmap, radius: Double) -> CGImage? {
        let input = CIImage(cgImage: src.makeCGImage())
        let extent = input.extent
        let blurred = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.15, kCIInputBrightnessKey: 0.06])
            .cropped(to: extent)
        return ciContext.createCGImage(blurred, from: extent, format: .RGBA8, colorSpace: Bitmap.colorSpace)
    }

    static func gradient(_ stops: [(CGFloat, RGBA)]) -> CGGradient {
        CGGradient(colorsSpace: Bitmap.colorSpace, colors: stops.map { $0.1.cgColor } as CFArray,
                   locations: stops.map { $0.0 })!
    }

    // MARK: Liquid Glass (Clear, Clear Dark, Tinted, Dark)

    public enum LiquidMode: Sendable { case clearLight, clearDark, tinted, dark }

    /// Plate fill (top and bottom of a vertical gradient), rim color and glyph shadow for each mode.
    struct LiquidLook {
        var plateTop: RGBA, plateBottom: RGBA
        var rim: RGBA, rimStrength: Double
        var innerGlow: Double
        var outerShadow: Double
        var glyphShadow: Double
    }

    static func look(_ mode: LiquidMode, color: RGBA) -> LiquidLook {
        switch mode {
        case .clearLight:
            // Almost no fill: whatever is behind the icon (wallpaper, Finder window, Dock) shows through.
            return LiquidLook(plateTop: RGBA(1, 1, 1, 0.22), plateBottom: RGBA(1, 1, 1, 0.09),
                              rim: .white, rimStrength: 1, innerGlow: 0.34, outerShadow: 0.12, glyphShadow: 0.26)
        case .clearDark:
            return LiquidLook(plateTop: RGBA(0.02, 0.02, 0.04, 0.34), plateBottom: RGBA(0.02, 0.02, 0.04, 0.50),
                              rim: .white, rimStrength: 0.62, innerGlow: 0.14, outerShadow: 0.22, glyphShadow: 0.30)
        case .tinted:
            let c = color.withAlpha(1)
            return LiquidLook(plateTop: c.mixed(with: .white, 0.75).withAlpha(0.24), plateBottom: c.mixed(with: .white, 0.5).withAlpha(0.12),
                              rim: c.mixed(with: .white, 0.45), rimStrength: 1, innerGlow: 0.30, outerShadow: 0.12,
                              glyphShadow: 0.26)
        case .dark:
            return LiquidLook(plateTop: RGBA(0.17, 0.17, 0.19, 0.80), plateBottom: RGBA(0.03, 0.03, 0.04, 0.86),
                              rim: .white, rimStrength: 0.45, innerGlow: 0.08, outerShadow: 0.25, glyphShadow: 0.35)
        }
    }

    /// iOS 26 / Tahoe-style icon modes, drawn as a real translucent icon: the plate keeps a low alpha so the
    /// background behind the icon shows through, the glyph is opaque, and a thin rim catches the light at the
    /// top left. `.dark` keeps the glyph's original colors; the others recolor it.
    static func liquid(source src: Bitmap, mode: LiquidMode, color: RGBA, tuning: GlyphTuning? = nil,
                       material: GlassMaterial = .frosted, photo: CGImage? = nil, plateImage: CGImage? = nil) -> Bitmap {
        let s = src.width
        let k = CGFloat(s) / 1024
        let full = CGRect(x: 0, y: 0, width: s, height: s)
        let body = bodyRect(size: s)
        let plate = squirclePath(in: body)
        let style = look(mode, color: color)
        let dark = mode == .clearDark || mode == .dark

        var (glyph, kind) = extractGlyph(src, tuning: tuning)
        var scale: CGFloat = 0.94
        switch (kind, mode) {
        case (.inset, .dark) where plateImage == nil:
            scale = 0.66  // Busy icon in Dark: float the whole original on the dark plate.
        case (.inset, _):
            glyph = luminanceGlyph(src); scale = 0.84  // Keep only the icon's brightest structure.
        case (.shaped, _):
            scale = 0.80
        default:
            break
        }
        scale *= CGFloat(1 - (tuning?.effectivePadding ?? 0))
        if plateImage != nil {
            glyph = frostGlyph(glyph, color: .white, opacity: 0.97)  // Mosaic: a white glass glyph over the photo.
        } else {
            switch mode {
            case .clearLight: glyph = frostGlyph(glyph, color: .white, opacity: 0.95)
            case .clearDark: glyph = frostGlyph(glyph, color: color.withAlpha(1).mixed(with: .white, 0.55), opacity: 0.92)
            case .tinted: glyph = frostGlyph(glyph, color: color.withAlpha(1), opacity: 0.96)
            case .dark: liftDarkGrays(&glyph)
            }
        }
        let glyphImage = glyph.makeCGImage()
        let floatsOriginal = kind == .inset && mode == .dark && plateImage == nil

        // The glyph on its own layer, so materials can bend it (Fluted) or split its colors (Prism).
        let gw = CGFloat(s) * scale
        let grect = CGRect(x: (CGFloat(s) - gw) / 2, y: (CGFloat(s) - gw) / 2 + 4 * k, width: gw, height: gw)
        var layer = Bitmap(width: s, height: s)
        layer.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.addPath(squirclePath(in: body.insetBy(dx: 12 * k, dy: 12 * k))); ctx.clip()
            if floatsOriginal {
                ctx.addPath(squirclePath(in: CGRect(x: grect.minX + gw * 100 / 1024, y: grect.minY + gw * 100 / 1024,
                                                    width: gw * 824 / 1024, height: gw * 824 / 1024)))
                ctx.clip()
            }
            ctx.draw(glyphImage, in: grect)
        }
        if material == .fluted { GlassMaterials.refract(&layer, body: body) }
        let layerImage = layer.makeCGImage()

        var out = Bitmap(width: s, height: s)
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.setShouldAntialias(true)
            let inverse = CGMutablePath()
            inverse.addRect(full.insetBy(dx: -200 * k, dy: -200 * k))
            inverse.addPath(plate)

            // 1. A soft shadow outside the plate only, so it never darkens the see-through plate itself.
            ctx.saveGState()
            ctx.addPath(inverse); ctx.clip(using: .evenOdd)
            ctx.setShadow(offset: CGSize(width: 0, height: -8 * k), blur: 26 * k, color: RGBA(0, 0, 0, style.outerShadow).cgColor)
            ctx.addPath(plate); ctx.setFillColor(RGBA.black.cgColor); ctx.fillPath()
            ctx.restoreGState()

            // 2. Plate: a low-alpha vertical gradient (over a photo slice for mosaics, or a blurred photo for
            // Photo glass), then the material's own texture.
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            if let plateImage {
                GlassMaterials.drawAspectFill(plateImage, in: body, ctx: ctx)
            } else if material == .photo, let photo {
                GlassMaterials.drawPhotoGlass(photo, body: body, ctx: ctx, k: k, dark: dark)
            }
            ctx.drawLinearGradient(gradient([(0, style.plateTop), (1, style.plateBottom)]),
                                   start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
            if material == .fluted { GlassMaterials.drawRibs(body: body, ctx: ctx, dark: dark, overGlyph: false) }
            // Inner glow hugging the edge: the thickness of the glass.
            ctx.setShadow(offset: CGSize(width: 0, height: -3 * k), blur: 22 * k, color: style.rim.withAlpha(style.innerGlow).cgColor)
            ctx.addPath(inverse); ctx.setFillColor(style.rim.withAlpha(1).cgColor); ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()

            // 3. Glyph with a very soft shadow beneath (Prism: faint red and blue fringes first).
            ctx.saveGState()
            if material == .prism { GlassMaterials.drawDispersion(layer, ctx: ctx, k: k, full: full) }
            // Two shadows: a tight one that outlines the glyph on light backgrounds, and a soft one for depth.
            ctx.setShadow(offset: CGSize(width: 0, height: -2 * k), blur: 5 * k, color: RGBA(0, 0, 0, style.glyphShadow * 0.6).cgColor)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setShadow(offset: CGSize(width: 0, height: -8 * k), blur: 22 * k, color: RGBA(0, 0, 0, style.glyphShadow).cgColor)
            ctx.draw(layerImage, in: full)
            ctx.endTransparencyLayer()
            ctx.restoreGState()

            // 3b. Surface details that sit on top of the glyph.
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            switch material {
            case .fluted: GlassMaterials.drawRibs(body: body, ctx: ctx, dark: dark, overGlyph: true)
            case .dew: GlassMaterials.drawDew(body: body, ctx: ctx, k: k, dark: dark)
            default: break
            }
            ctx.restoreGState()

            // 4. Rim: a thin bright edge, strongest at the top left and fading toward the bottom right, where
            // it catches a little light again.
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            ctx.addPath(plate); ctx.setLineWidth(7 * k); ctx.replacePathWithStrokedPath(); ctx.clip()
            let r = style.rim, st = style.rimStrength
            ctx.drawLinearGradient(gradient([(0, r.withAlpha(0.95 * st)), (0.35, r.withAlpha(0.55 * st)),
                                             (0.7, r.withAlpha(0.12 * st)), (1, r.withAlpha(0.40 * st))]),
                                   start: CGPoint(x: body.minX + body.width * 0.1, y: body.maxY - body.height * 0.1),
                                   end: CGPoint(x: body.maxX - body.width * 0.1, y: body.minY + body.height * 0.1), options: [])
            ctx.restoreGState()
            if material == .prism { GlassMaterials.drawPrismRim(plate: plate, body: body, ctx: ctx, k: k) }
            // A hairline just outside the rim keeps the plate's outline visible on white backgrounds.
            ctx.addPath(plate); ctx.setLineWidth(1.5 * k)
            ctx.setStrokeColor(RGBA(0, 0, 0, mode == .dark ? 0.30 : 0.10).cgColor); ctx.strokePath()
        }
        return out
    }

    /// Recolors a glyph as a single frosted color. The glyph's internal shading survives as small brightness
    /// and opacity differences, so multi-part glyphs stay readable.
    static func frostGlyph(_ glyph: Bitmap, color: RGBA, opacity: Double) -> Bitmap {
        var out = glyph
        out.pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            while i < p.count {
                let a = Int(p[i + 3])
                if a > 0 {
                    let r = min(255, Int(p[i]) * 255 / a), g = min(255, Int(p[i + 1]) * 255 / a), b = min(255, Int(p[i + 2]) * 255 / a)
                    let l = Double((54 * r + 183 * g + 19 * b) >> 8) / 255
                    let na = Double(a) * opacity * (0.86 + 0.14 * l)
                    let v = 0.93 + 0.07 * l
                    p[i] = UInt8(min(255, (color.r * v * na).rounded()))
                    p[i + 1] = UInt8(min(255, (color.g * v * na).rounded()))
                    p[i + 2] = UInt8(min(255, (color.b * v * na).rounded()))
                    p[i + 3] = UInt8(na.rounded())
                }
                i += 4
            }
        }
        return out
    }

    /// Dark mode: near-black, unsaturated glyph parts (Notion's outlines, black text) would vanish on the dark
    /// plate, so their brightness is inverted. Colored parts are kept as they are.
    static func liftDarkGrays(_ glyph: inout Bitmap) {
        glyph.pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            while i < p.count {
                let a = Int(p[i + 3])
                if a > 0 {
                    let r = min(255, Int(p[i]) * 255 / a), g = min(255, Int(p[i + 1]) * 255 / a), b = min(255, Int(p[i + 2]) * 255 / a)
                    let mx = max(r, g, b), mn = min(r, g, b)
                    if mx < 110 && mx - mn < 40 {
                        let v = Double(255 - mx) / 255 * 0.92
                        let c = UInt8((v * Double(a)).rounded())
                        p[i] = c; p[i + 1] = c; p[i + 2] = c
                    }
                }
                i += 4
            }
        }
    }

    /// For icons whose background is too busy to separate (e.g. Ghostty's window art): keeps the icon's
    /// brightest structure as the glyph, with alpha ramping up from the median brightness. Icons that are
    /// mostly light are inverted, so their dark marks become the glyph.
    static func luminanceGlyph(_ src: Bitmap, invert forced: Bool? = nil, insetFraction: Double? = nil) -> Bitmap {
        let s = src.width
        let inside = insideMask(size: s, insetFraction: insetFraction ?? 26.0 / 824)
        func luma(_ i: Int) -> Double {
            let a = Double(src.pixels[i + 3])
            guard a > 0 else { return 0 }
            return (0.2126 * Double(src.pixels[i]) + 0.7152 * Double(src.pixels[i + 1]) + 0.0722 * Double(src.pixels[i + 2])) / a
        }
        var samples: [Double] = []
        for i in stride(from: 0, to: src.pixels.count, by: 4 * 5) where inside.pixels[i + 3] > 128 && src.pixels[i + 3] > 128 {
            samples.append(luma(i))
        }
        guard samples.count > 100 else { return src }
        samples.sort()
        let p = { (q: Double) in samples[min(samples.count - 1, Int(Double(samples.count) * q))] }
        let invert = forced ?? (p(0.5) > 0.55)
        let lo = invert ? 1 - p(0.5) : p(0.5) + 0.04
        let hi = max(lo + 0.08, invert ? 1 - p(0.04) : p(0.96))
        var out = Bitmap(width: s, height: s)
        for i in stride(from: 0, to: src.pixels.count, by: 4) where inside.pixels[i + 3] > 0 && src.pixels[i + 3] > 0 {
            let l = invert ? 1 - luma(i) : luma(i)
            let t = min(max((l - lo) / (hi - lo), 0), 1)
            let m = t * t * (3 - 2 * t) * Double(src.pixels[i + 3]) / 255 * Double(inside.pixels[i + 3]) / 255
            let v = UInt8((m * 255).rounded())
            out.pixels[i] = v; out.pixels[i + 1] = v; out.pixels[i + 2] = v; out.pixels[i + 3] = v
        }
        return out
    }

    /// "Metal" (1.0's Glass): a frosted, mostly opaque plate tinted by the icon's own colors, a lifted glyph in
    /// its original colors, a specular top edge and a bright rim. It reads as polished metal rather than glass.
    static func metal(source src: Bitmap, tint: RGBA, tuning: GlyphTuning? = nil) -> Bitmap {
        let s = src.width
        let k = CGFloat(s) / 1024
        let full = CGRect(x: 0, y: 0, width: s, height: s)
        let body = bodyRect(size: s)
        let plate = squirclePath(in: body)
        let (glyph, kind) = extractGlyph(src, tuning: tuning)
        let glyphImage = glyph.makeCGImage()
        let frost = frosted(src, radius: 70 * k)

        var out = Bitmap(width: s, height: s)
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.setShouldAntialias(true)

            // 1. Plate: frosted backdrop + tint + white wash, with an outer drop shadow.
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: RGBA(0, 0, 0, 0.30).cgColor)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.addPath(plate); ctx.clip()
            if let frost {
                ctx.setAlpha(kind == .shaped ? 0.30 : 0.48)
                ctx.draw(frost, in: full)
                ctx.setAlpha(1)
            }
            ctx.setFillColor(tint.withAlpha(0.16).cgColor); ctx.fill(full)
            ctx.drawLinearGradient(gradient([(0, RGBA(1, 1, 1, 0.26)), (1, RGBA(1, 1, 1, 0.03))]),
                                   start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
            ctx.endTransparencyLayer()
            ctx.restoreGState()

            // 2. Inner shadow along the bottom (glass thickness) and inner glow along the top.
            let inverse = CGMutablePath()
            inverse.addRect(full.insetBy(dx: -200 * k, dy: -200 * k))
            inverse.addPath(plate)
            for (dy, blur, color) in [(16 * k, 40 * k, RGBA(0, 0, 0, 0.30)), (-12 * k, 26 * k, RGBA(1, 1, 1, 0.55))] {
                ctx.saveGState()
                ctx.addPath(plate); ctx.clip()
                ctx.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: color.cgColor)
                ctx.addPath(inverse)
                ctx.setFillColor(RGBA(color.r, color.g, color.b, 1).cgColor)
                ctx.fillPath(using: .evenOdd)
                ctx.restoreGState()
            }

            // 3. Glyph, slightly lifted with a soft shadow beneath.
            ctx.saveGState()
            ctx.addPath(squirclePath(in: body.insetBy(dx: 16 * k, dy: 16 * k))); ctx.clip()
            let scale: CGFloat = (kind == .inset ? 0.66 : 0.94) * CGFloat(1 - (tuning?.effectivePadding ?? 0))
            let gw = CGFloat(s) * scale
            let grect = CGRect(x: (CGFloat(s) - gw) / 2, y: (CGFloat(s) - gw) / 2 + 8 * k, width: gw, height: gw)
            ctx.setShadow(offset: CGSize(width: 0, height: -14 * k), blur: 24 * k,
                          color: RGBA(0, 0, 0, 0.38).cgColor)
            if kind == .inset {
                // Busy backgrounds: float the whole original icon, clipped to its own squircle.
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.addPath(squirclePath(in: CGRect(x: grect.minX + gw * 100 / 1024, y: grect.minY + gw * 100 / 1024,
                                                    width: gw * 824 / 1024, height: gw * 824 / 1024)))
                ctx.clip()
                ctx.draw(glyphImage, in: grect)
                ctx.endTransparencyLayer()
            } else {
                ctx.draw(glyphImage, in: grect)
            }
            ctx.restoreGState()

            // 4. Specular highlight: broad soft bloom plus a crisp crescent on the top edge.
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            ctx.saveGState()
            ctx.translateBy(x: body.midX, y: body.maxY - 40 * k)
            ctx.scaleBy(x: 1, y: 0.36)
            ctx.drawRadialGradient(gradient([(0, RGBA(1, 1, 1, 0.42)), (1, RGBA(1, 1, 1, 0))]),
                                   startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 440 * k, options: [])
            ctx.restoreGState()
            let crescent = CGMutablePath()
            crescent.addPath(plate)
            crescent.addPath(plate, transform: CGAffineTransform(translationX: 0, y: -22 * k))
            ctx.addPath(crescent); ctx.clip(using: .evenOdd)
            ctx.drawLinearGradient(gradient([(0, RGBA(1, 1, 1, 0.95)), (1, RGBA(1, 1, 1, 0))]),
                                   start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.midY + 120 * k), options: [])
            ctx.restoreGState()

            // 5. Rim: thin bright edge, brighter at the top, catching light again at the bottom.
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            ctx.addPath(plate); ctx.setLineWidth(9 * k); ctx.replacePathWithStrokedPath(); ctx.clip()
            ctx.drawLinearGradient(gradient([(0, RGBA(1, 1, 1, 0.95)), (0.45, RGBA(1, 1, 1, 0.22)), (1, RGBA(1, 1, 1, 0.6))]),
                                   start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
            ctx.restoreGState()
            ctx.addPath(plate); ctx.setLineWidth(1.5 * k)
            ctx.setStrokeColor(RGBA(0, 0, 0, 0.16).cgColor); ctx.strokePath()
        }
        return out
    }
}
