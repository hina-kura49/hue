import Foundation
import CoreGraphics
import AppKit

/// Fictional app icons for README images and demos, so Hue's marketing never shows other companies' logos.
/// Each one is a simple shape or letter on a colored squircle, drawn on the 1024 macOS icon grid.
public enum SampleIcons {
    public struct Sample: Sendable {
        public var name: String
        public var top: RGBA, bottom: RGBA
        public var glyph: Glyph
    }
    public enum Glyph: Sendable { case sun, kite, letter(String), orbit, cloud, leaf, wave, bolt }

    public static let all: [Sample] = [
        Sample(name: "Lumen", top: RGBA(hex: "#ffb547"), bottom: RGBA(hex: "#ff6a3d"), glyph: .sun),
        Sample(name: "Kite", top: RGBA(hex: "#2fd3c4"), bottom: RGBA(hex: "#138a9e"), glyph: .kite),
        Sample(name: "Mochi", top: RGBA(hex: "#ff9cc2"), bottom: RGBA(hex: "#e2558f"), glyph: .letter("M")),
        Sample(name: "Orbit", top: RGBA(hex: "#6c7bff"), bottom: RGBA(hex: "#3a2fb8"), glyph: .orbit),
        Sample(name: "Nimbus", top: RGBA(hex: "#7cc8ff"), bottom: RGBA(hex: "#3a86e8"), glyph: .cloud),
        Sample(name: "Fern", top: RGBA(hex: "#5fd17a"), bottom: RGBA(hex: "#1f8a4c"), glyph: .leaf),
        Sample(name: "Tide", top: RGBA(hex: "#2b3a55"), bottom: RGBA(hex: "#0f1626"), glyph: .wave),
        Sample(name: "Volt", top: RGBA(hex: "#f9f3e6"), bottom: RGBA(hex: "#e9dfc9"), glyph: .bolt),
    ]

    public static func render(_ s: Sample, size: Int = 1024) -> CGImage {
        let k = CGFloat(size) / 1024
        var bmp = Bitmap(width: size, height: size)
        bmp.withContext { ctx in
            let body = IconRenderer.bodyRect(size: size)
            let path = IconRenderer.squirclePath(in: body)
            // Soft drop shadow like real macOS icons.
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: RGBA(0, 0, 0, 0.3).cgColor)
            ctx.addPath(path); ctx.setFillColor(s.bottom.cgColor); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(path); ctx.clip()
            let g = CGGradient(colorsSpace: Bitmap.colorSpace, colors: [s.top.cgColor, s.bottom.cgColor] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
            let ink = s.glyph.isDarkInk(on: s) ? RGBA(hex: "#2a2a2e") : RGBA.white
            ctx.setFillColor(ink.cgColor); ctx.setStrokeColor(ink.cgColor)
            let c = CGPoint(x: body.midX, y: body.midY)
            switch s.glyph {
            case .sun:
                ctx.fillEllipse(in: CGRect(x: c.x - 130 * k, y: c.y - 130 * k, width: 260 * k, height: 260 * k))
                ctx.setLineWidth(34 * k); ctx.setLineCap(.round)
                for i in 0..<8 {
                    let a = Double(i) * .pi / 4
                    ctx.move(to: CGPoint(x: c.x + cos(a) * 200 * k, y: c.y + sin(a) * 200 * k))
                    ctx.addLine(to: CGPoint(x: c.x + cos(a) * 270 * k, y: c.y + sin(a) * 270 * k))
                }
                ctx.strokePath()
            case .kite:
                ctx.move(to: CGPoint(x: c.x, y: c.y + 260 * k)); ctx.addLine(to: CGPoint(x: c.x + 170 * k, y: c.y + 30 * k))
                ctx.addLine(to: CGPoint(x: c.x, y: c.y - 230 * k)); ctx.addLine(to: CGPoint(x: c.x - 170 * k, y: c.y + 30 * k))
                ctx.closePath(); ctx.fillPath()
            case .letter(let l):
                let font = NSFont.systemFont(ofSize: 520 * k, weight: .heavy)
                let str = NSAttributedString(string: l, attributes: [.font: font, .foregroundColor: NSColor(cgColor: ink.cgColor)!])
                let line = CTLineCreateWithAttributedString(str)
                let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                ctx.textPosition = CGPoint(x: c.x - b.midX, y: c.y - b.midY)
                CTLineDraw(line, ctx)
            case .orbit:
                ctx.fillEllipse(in: CGRect(x: c.x - 105 * k, y: c.y - 105 * k, width: 210 * k, height: 210 * k))
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: -0.45)
                ctx.setLineWidth(30 * k)
                ctx.strokeEllipse(in: CGRect(x: -290 * k, y: -105 * k, width: 580 * k, height: 210 * k))
                ctx.restoreGState()
            case .cloud:
                for (dx, dy, r) in [(-120.0, -40.0, 120.0), (40.0, 30.0, 165.0), (170.0, -50.0, 105.0)] {
                    ctx.fillEllipse(in: CGRect(x: c.x + (dx - r) * k, y: c.y + (dy - r) * k, width: 2 * r * k, height: 2 * r * k))
                }
                ctx.fill(CGRect(x: c.x - 120 * k, y: c.y - 160 * k, width: 290 * k, height: 120 * k))
            case .leaf:
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: .pi / 4)
                let leaf = CGMutablePath()
                leaf.move(to: CGPoint(x: 0, y: 280 * k))
                leaf.addQuadCurve(to: CGPoint(x: 0, y: -280 * k), control: CGPoint(x: 300 * k, y: 0))
                leaf.addQuadCurve(to: CGPoint(x: 0, y: 280 * k), control: CGPoint(x: -300 * k, y: 0))
                ctx.addPath(leaf); ctx.fillPath()
                ctx.setStrokeColor(s.bottom.cgColor); ctx.setLineWidth(18 * k); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: 0, y: -330 * k)); ctx.addLine(to: CGPoint(x: 0, y: 200 * k)); ctx.strokePath()
                ctx.restoreGState()
            case .wave:
                ctx.setLineWidth(40 * k); ctx.setLineCap(.round)
                for row in 0..<3 {
                    let y = c.y + CGFloat(row - 1) * 130 * k
                    ctx.move(to: CGPoint(x: c.x - 260 * k, y: y))
                    ctx.addCurve(to: CGPoint(x: c.x, y: y), control1: CGPoint(x: c.x - 190 * k, y: y + 90 * k), control2: CGPoint(x: c.x - 70 * k, y: y + 90 * k))
                    ctx.addCurve(to: CGPoint(x: c.x + 260 * k, y: y), control1: CGPoint(x: c.x + 70 * k, y: y - 90 * k), control2: CGPoint(x: c.x + 190 * k, y: y - 90 * k))
                }
                ctx.setStrokeColor(RGBA(hex: "#7ee8fa").cgColor); ctx.strokePath()
            case .bolt:
                ctx.setFillColor(RGBA(hex: "#ff9f0a").cgColor)
                ctx.move(to: CGPoint(x: c.x + 60 * k, y: c.y + 300 * k)); ctx.addLine(to: CGPoint(x: c.x - 170 * k, y: c.y - 30 * k))
                ctx.addLine(to: CGPoint(x: c.x - 10 * k, y: c.y - 30 * k)); ctx.addLine(to: CGPoint(x: c.x - 60 * k, y: c.y - 300 * k))
                ctx.addLine(to: CGPoint(x: c.x + 170 * k, y: c.y + 40 * k)); ctx.addLine(to: CGPoint(x: c.x + 10 * k, y: c.y + 40 * k))
                ctx.closePath(); ctx.fillPath()
            }
            ctx.restoreGState()
        }
        return bmp.makeCGImage()
    }

    /// Image files that stand in for apps in demos and `huectl` ("demo apps").
    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "svg", "icns", "tiff"]

    public static func isImagePath(_ path: String) -> Bool { imageExtensions.contains((path as NSString).pathExtension.lowercased()) }

    /// Loads an icon image file on the macOS icon grid. Full-bleed artwork (no transparent margin, as in many
    /// web/app-store icons) is scaled into the 824 pt body and clipped to the squircle so it matches real icons.
    public static func iconSource(from url: URL, size: Int = 1024) -> CGImage? {
        guard let img = CustomImageStore.load(url) else { return nil }
        let probe = Bitmap(cgImage: img, width: 64, height: 64)
        let fullBleed = probe.alpha(x: 2, y: 32) > 200 && probe.alpha(x: 32, y: 2) > 200
        guard fullBleed else { return Bitmap(cgImage: img, width: size, height: size).makeCGImage() }
        var out = Bitmap(width: size, height: size)
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.addPath(IconRenderer.squirclePath(in: IconRenderer.bodyRect(size: size))); ctx.clip()
            ctx.draw(img, in: IconRenderer.bodyRect(size: size))
        }
        return out.makeCGImage()
    }

    /// Fictional icons that automatic separation gets wrong, for showing what recipes fix:
    /// "Confetti" (a white star on four loud colors) and "Arcade" (a bright glyph in the corner of a framed,
    /// scanlined screen).
    public static let hardNames = ["Confetti", "Arcade"]

    public static func renderHard(_ name: String, size: Int = 1024) -> CGImage {
        let k = CGFloat(size) / 1024
        var bmp = Bitmap(width: size, height: size)
        bmp.withContext { ctx in
            let body = IconRenderer.bodyRect(size: size)
            let path = IconRenderer.squirclePath(in: body)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: RGBA(0, 0, 0, 0.3).cgColor)
            ctx.addPath(path); ctx.setFillColor(RGBA(hex: "#333333").cgColor); ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(path); ctx.clip()
            let c = CGPoint(x: body.midX, y: body.midY)
            if name == "Confetti" {
                for (i, hex) in ["#ff5a5f", "#2ec4b6", "#3a86ff", "#ffbe0b"].enumerated() {
                    ctx.setFillColor(RGBA(hex: hex).cgColor)
                    ctx.fill(CGRect(x: body.minX + CGFloat(i % 2) * body.width / 2, y: body.minY + CGFloat(i / 2) * body.height / 2,
                                    width: body.width / 2, height: body.height / 2))
                }
                let star = CGMutablePath()
                for i in 0..<10 {
                    let a = Double(i) * .pi / 5 + .pi / 2, r = (i % 2 == 0 ? 250.0 : 105.0) * k
                    let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                }
                star.closeSubpath()
                ctx.addPath(star); ctx.setFillColor(RGBA.white.cgColor); ctx.fillPath()
            } else {
                // Metal frame, dark screen with scanlines, a bright glyph in the top-left corner.
                ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(hex: "#d9dde3")), (1, RGBA(hex: "#7d838c"))]),
                                       start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
                let screen = body.insetBy(dx: 70 * k, dy: 70 * k)
                ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 90 * k, cornerHeight: 90 * k, transform: nil))
                ctx.setFillColor(RGBA(hex: "#101a4a").cgColor); ctx.fillPath()
                ctx.setFillColor(RGBA(hex: "#1f2d78").cgColor)
                for y in stride(from: screen.minY, to: screen.maxY, by: 14 * k) { ctx.fill(CGRect(x: screen.minX, y: y, width: screen.width, height: 5 * k)) }
                let g = CGPoint(x: screen.minX + 190 * k, y: screen.maxY - 200 * k)
                ctx.setFillColor(RGBA(hex: "#9ff3ff").cgColor)
                ctx.addPath(CGPath(roundedRect: CGRect(x: g.x - 110 * k, y: g.y - 120 * k, width: 220 * k, height: 230 * k),
                                   cornerWidth: 100 * k, cornerHeight: 100 * k, transform: nil))
                ctx.fillPath()
                ctx.setFillColor(RGBA(hex: "#101a4a").cgColor)
                ctx.fillEllipse(in: CGRect(x: g.x - 60 * k, y: g.y + 10 * k, width: 36 * k, height: 44 * k))
                ctx.fillEllipse(in: CGRect(x: g.x + 24 * k, y: g.y + 10 * k, width: 36 * k, height: 44 * k))
                ctx.setFillColor(RGBA(hex: "#4d61c9").cgColor)
                for i in 0..<3 { ctx.fill(CGRect(x: screen.minX + 80 * k, y: screen.minY + (80 + CGFloat(i) * 60) * k, width: (380 - CGFloat(i) * 90) * k, height: 26 * k)) }
            }
        }
        return bmp.makeCGImage()
    }

    /// Writes every sample as `<Name>.png` into `dir`.
    public static func write(to dir: URL, size: Int = 1024) throws -> [URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try all.map { s in
            let url = dir.appendingPathComponent("\(s.name).png")
            try writePNG(render(s, size: size), to: url)
            return url
        }
    }
}

extension SampleIcons.Glyph {
    func isDarkInk(on s: SampleIcons.Sample) -> Bool { min(s.top.r, s.top.g, s.top.b) > 0.85 }
}
