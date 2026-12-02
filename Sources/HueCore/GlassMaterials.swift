import Foundation
import CoreGraphics
import CoreImage

/// Drawing helpers for the glass materials (Fluted, Prism, Dew, Photo glass). Everything is drawn with low
/// alpha inside the plate, so the plate stays see-through. Random-looking details use a fixed seed, so every
/// render is identical.
enum GlassMaterials {

    // MARK: Fluted (reeded glass)

    static func ribWidth(_ body: CGRect) -> CGFloat { body.width / 9 }

    /// Bends the glyph layer like vertical reeded glass: each rib shows a slightly magnified, shifted copy of
    /// what is behind it, so straight edges break into stripes.
    static func refract(_ layer: inout Bitmap, body: CGRect) {
        let w = layer.width, h = layer.height
        let rw = Double(ribWidth(body)), x0 = Double(body.minX)
        let src = layer.pixels
        var map = [Int](repeating: 0, count: w)
        for x in 0..<w {
            let rel = Double(x) - x0
            let ribIndex = (rel / rw).rounded(.down)
            let center = x0 + (ribIndex + 0.5) * rw
            // A cylinder lens: magnify toward the rib's center, plus a small shift that alternates per rib.
            let shift = (Int(ribIndex) % 2 == 0 ? 1.0 : -1.0) * rw * 0.06
            let xs = center + (Double(x) - center) * 0.72 + shift
            map[x] = min(max(Int(xs.rounded()), 0), w - 1)
        }
        let y0 = max(0, Int(body.minY)), y1 = min(h, Int(body.maxY.rounded(.up)))
        let xa = max(0, Int(body.minX)), xb = min(w, Int(body.maxX.rounded(.up)))
        for y in y0..<y1 {
            let row = y * w * 4
            for x in xa..<xb {
                let si = row + map[x] * 4, di = row + x * 4
                layer.pixels[di] = src[si]; layer.pixels[di + 1] = src[si + 1]
                layer.pixels[di + 2] = src[si + 2]; layer.pixels[di + 3] = src[si + 3]
            }
        }
    }

    /// Light and shade across each rib. Under the glyph: the rounded surface; over it: thin specular lines.
    static func drawRibs(body: CGRect, ctx: CGContext, dark: Bool, overGlyph: Bool) {
        let rw = ribWidth(body)
        let n = Int((body.width / rw).rounded(.up))
        let hi = dark ? 0.16 : 0.30
        for i in 0..<n {
            let x = body.minX + CGFloat(i) * rw
            let rect = CGRect(x: x, y: body.minY, width: rw, height: body.height)
            ctx.saveGState()
            ctx.clip(to: rect)
            if overGlyph {
                ctx.setFillColor(RGBA(1, 1, 1, hi * 0.9).cgColor)
                ctx.fill(CGRect(x: x + rw * 0.08, y: body.minY, width: max(1, rw * 0.06), height: body.height))
                ctx.setFillColor(RGBA(0, 0, 0, dark ? 0.16 : 0.10).cgColor)
                ctx.fill(CGRect(x: x + rw - max(1, rw * 0.04), y: body.minY, width: max(1, rw * 0.04), height: body.height))
            } else {
                ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(1, 1, 1, hi)), (0.35, RGBA(1, 1, 1, hi * 0.15)),
                                                              (0.8, RGBA(0, 0, 0, dark ? 0.14 : 0.08)), (1, RGBA(1, 1, 1, hi * 0.6))]),
                                       start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.maxX, y: 0), options: [])
            }
            ctx.restoreGState()
        }
    }

    // MARK: Prism

    /// Faint red and blue copies of the glyph, offset to either side: light splitting at the glyph's edges.
    static func drawDispersion(_ layer: Bitmap, ctx: CGContext, k: CGFloat, full: CGRect) {
        for (tint, dx, dy) in [(RGBA(1, 0.2, 0.3), -10 * k, 4 * k), (RGBA(0.2, 0.5, 1), 10 * k, -4 * k), (RGBA(0.3, 1, 0.5), 0, 9 * k)] {
            var copy = layer
            copy.pixels.withUnsafeMutableBufferPointer { p in
                var i = 0
                while i < p.count {
                    let a = Double(p[i + 3]) * 0.7
                    p[i] = UInt8(tint.r * a); p[i + 1] = UInt8(tint.g * a); p[i + 2] = UInt8(tint.b * a); p[i + 3] = UInt8(a)
                    i += 4
                }
            }
            ctx.draw(copy.makeCGImage(), in: full.offsetBy(dx: dx, dy: dy))
        }
    }

    /// A rainbow band just inside the rim, strongest on the top-left and bottom-right edges.
    static func drawPrismRim(plate: CGPath, body: CGRect, ctx: CGContext, k: CGFloat) {
        let c = CGPoint(x: body.midX, y: body.midY)
        let radius = body.width
        let sectors = 120
        for (width, alpha) in [(70 * k, 0.20), (40 * k, 0.30), (18 * k, 0.42)] {
            ctx.saveGState()
            ctx.addPath(plate); ctx.clip()
            ctx.addPath(plate); ctx.setLineWidth(width); ctx.replacePathWithStrokedPath(); ctx.clip()
            for i in 0..<sectors {
                let a0 = Double(i) / Double(sectors) * 2 * .pi, a1 = Double(i + 1) / Double(sectors) * 2 * .pi + 0.002
                let mid = (a0 + a1) / 2
                // Diagonal weighting: light enters top left and leaves bottom right.
                let weight = 0.25 + 0.75 * abs(cos(mid - 3 * .pi / 4))
                let hue = mid / (2 * .pi)
                ctx.setFillColor(RGBA.hsb(hue, 0.75, 1).withAlpha(alpha * weight).cgColor)
                ctx.move(to: c)
                ctx.addLine(to: CGPoint(x: c.x + cos(a0) * radius, y: c.y + sin(a0) * radius))
                ctx.addLine(to: CGPoint(x: c.x + cos(a1) * radius, y: c.y + sin(a1) * radius))
                ctx.closePath(); ctx.fillPath()
            }
            ctx.restoreGState()
        }
    }

    // MARK: Dew

    struct Drop { var x: CGFloat, y: CGFloat, r: CGFloat }

    /// Fixed pseudo-random droplets (unit coordinates inside the body; radius as a fraction of the body).
    static let drops: [Drop] = {
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        var out: [Drop] = []
        while out.count < 24 {
            let x = next(), y = next()
            let big = next() < 0.25
            let r = big ? 0.05 + next() * 0.035 : 0.016 + next() * 0.024
            // Stay inside the squircle with a margin.
            let dx = abs(x - 0.5) * 2, dy = abs(y - 0.5) * 2
            guard pow(dx + r * 2, 5) + pow(dy + r * 2, 5) < 0.8 else { continue }
            if out.contains(where: { hypot($0.x - x, $0.y - y) < Double($0.r) + r + 0.01 }) { continue }
            out.append(Drop(x: x, y: y, r: r))
        }
        return out
    }()

    static func drawDew(body: CGRect, ctx: CGContext, k: CGFloat, dark: Bool) {
        for d in drops {
            let r = d.r * body.width
            let c = CGPoint(x: body.minX + d.x * body.width, y: body.minY + d.y * body.height)
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            // Contact shadow below and right.
            ctx.setFillColor(RGBA(0, 0, 0, dark ? 0.24 : 0.16).cgColor)
            ctx.fillEllipse(in: rect.offsetBy(dx: r * 0.12, dy: -r * 0.18))
            // The drop inverts what is behind it: dark at the top, bright at the bottom.
            ctx.saveGState()
            ctx.addEllipse(in: rect); ctx.clip()
            ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(0, 0, 0, dark ? 0.30 : 0.22)), (0.5, RGBA(1, 1, 1, 0.10)),
                                                          (1, RGBA(1, 1, 1, dark ? 0.40 : 0.55))]),
                                   start: CGPoint(x: c.x, y: rect.maxY), end: CGPoint(x: c.x, y: rect.minY), options: [])
            ctx.restoreGState()
            ctx.addEllipse(in: rect.insetBy(dx: 0.5 * k, dy: 0.5 * k))
            ctx.setStrokeColor(RGBA(1, 1, 1, 0.45).cgColor); ctx.setLineWidth(max(0.6, 1.4 * k)); ctx.strokePath()
            // Specular highlight at the top left.
            let hr = r * 0.34
            ctx.setFillColor(RGBA(1, 1, 1, 0.92).cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.5, y: c.y + r * 0.18, width: hr * 1.4, height: hr))
        }
    }

    // MARK: Photo glass

    /// The photo, aspect-filled into the body and blurred, at partial opacity: frosted glass with a picture
    /// behind it. The plate stays translucent.
    static func drawPhotoGlass(_ photo: CGImage, body: CGRect, ctx: CGContext, k: CGFloat, dark: Bool) {
        let s = Int(body.maxX + body.minX)
        var bmp = Bitmap(width: s, height: s)
        bmp.withContext { drawAspectFill(photo, in: body.insetBy(dx: -20 * k, dy: -20 * k), ctx: $0) }
        let image = IconRenderer.frosted(bmp, radius: Double(8 * k)) ?? bmp.makeCGImage()
        ctx.saveGState()
        ctx.setAlpha(dark ? 0.50 : 0.58)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: s, height: s))
        ctx.restoreGState()
        // A white (or smoky) frost over the picture.
        ctx.setFillColor((dark ? RGBA(0.02, 0.02, 0.04, 0.12) : RGBA(1, 1, 1, 0.10)).cgColor)
        ctx.fill(body)
    }

    /// Draws `image` to fill `rect` (cropping the overflow).
    static func drawAspectFill(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        guard iw > 0, ih > 0 else { return }
        let k = max(rect.width / iw, rect.height / ih)
        let w = iw * k, h = ih * k
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
        ctx.restoreGState()
    }
}
