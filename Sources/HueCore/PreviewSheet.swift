import Foundation
import AppKit

/// Composes labeled icon grids into one PNG (used for previews, docs and promo images).
public enum PreviewSheet {
    public struct Cell {
        public let image: CGImage
        public init(_ image: CGImage) { self.image = image }
    }

    /// rows x columns grid. `rowLabels` go on the left, `columnLabels` on top.
    public static func grid(rows: [[CGImage]], rowLabels: [String], columnLabels: [String],
                            iconSize: Int = 160, title: String? = nil, dark: Bool = true) -> CGImage {
        let pad = 24, labelW = 190, headerH = 44 + (title == nil ? 0 : 56)
        let cols = rows.first?.count ?? 0
        let w = pad * 2 + labelW + cols * (iconSize + pad)
        let h = headerH + pad + rows.count * (iconSize + pad)
        var bmp = Bitmap(width: w, height: h)
        let fg = dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.1, alpha: 1)
        let sub = dark ? NSColor(white: 0.6, alpha: 1) : NSColor(white: 0.4, alpha: 1)
        bmp.withContext { ctx in
            // Background gradient so translucent (glass) icons read well.
            let bg = dark ? [RGBA(hex: "#20242c"), RGBA(hex: "#3a3350")] : [RGBA(hex: "#f3f1ec"), RGBA(hex: "#dfe6f0")]
            ctx.drawLinearGradient(IconRenderer.gradient([(0, bg[0]), (1, bg[1])]),
                                   start: .zero, end: CGPoint(x: w, y: h), options: [])
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            func text(_ s: String, _ x: Int, _ yTop: Int, size: CGFloat, color: NSColor, weight: NSFont.Weight = .medium, width: Int = 400) {
                let attr: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
                let str = NSAttributedString(string: s, attributes: attr)
                let sz = str.size()
                str.draw(with: NSRect(x: CGFloat(x), y: CGFloat(h - yTop) - sz.height, width: CGFloat(width), height: sz.height + 4),
                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            if let title { text(title, pad, pad, size: 30, color: fg, weight: .bold, width: w) }
            for (c, label) in columnLabels.enumerated() {
                let x = pad + labelW + c * (iconSize + pad)
                let str = NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold)])
                text(label, x + (iconSize - Int(str.size().width)) / 2, headerH - 30, size: 18, color: sub, weight: .semibold)
            }
            for (r, row) in rows.enumerated() {
                let yTop = headerH + pad + r * (iconSize + pad)
                text(rowLabels[r], pad, yTop + iconSize / 2 - 12, size: 18, color: fg, width: labelW - 10)
                for (c, img) in row.enumerated() {
                    let x = pad + labelW + c * (iconSize + pad)
                    ctx.interpolationQuality = .high
                    ctx.draw(img, in: CGRect(x: x, y: h - yTop - iconSize, width: iconSize, height: iconSize))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        return bmp.makeCGImage()
    }
}

public extension PreviewSheet {
    enum Backdrop: String, CaseIterable, Sendable {
        case wallpaper, light, dark
    }

    /// Paints a backdrop: a blue/green macOS-like wallpaper, a Finder-like light gray, or a dark gray.
    static func paint(_ backdrop: Backdrop, in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.clip(to: rect)
        switch backdrop {
        case .light:
            ctx.setFillColor(RGBA(hex: "#f2f2f4").cgColor); ctx.fill(rect)
        case .dark:
            ctx.setFillColor(RGBA(hex: "#1e1e20").cgColor); ctx.fill(rect)
        case .wallpaper:
            ctx.drawLinearGradient(IconRenderer.gradient([(0, RGBA(hex: "#0f3f9c")), (0.45, RGBA(hex: "#2a7fd4")),
                                                          (0.75, RGBA(hex: "#36b3a4")), (1, RGBA(hex: "#9fdcc8"))]),
                                   start: CGPoint(x: rect.maxX, y: rect.maxY), end: CGPoint(x: rect.minX, y: rect.minY), options: [])
            // Soft diagonal waves, like the iOS 26 / Tahoe wallpapers.
            for (i, c) in [RGBA(hex: "#7fd6ff"), RGBA(hex: "#0a2a7a"), RGBA(hex: "#45d1b0")].enumerated() {
                let wave = CGMutablePath()
                let y0 = rect.minY + rect.height * (0.25 + 0.25 * Double(i))
                wave.move(to: CGPoint(x: rect.minX - 50, y: y0))
                wave.addCurve(to: CGPoint(x: rect.maxX + 50, y: y0 + rect.height * 0.35),
                              control1: CGPoint(x: rect.minX + rect.width * 0.35, y: y0 + rect.height * 0.45),
                              control2: CGPoint(x: rect.minX + rect.width * 0.6, y: y0 - rect.height * 0.25))
                wave.addLine(to: CGPoint(x: rect.maxX + 50, y: rect.minY - 50))
                wave.addLine(to: CGPoint(x: rect.minX - 50, y: rect.minY - 50))
                wave.closeSubpath()
                ctx.addPath(wave)
                ctx.setFillColor(c.withAlpha(i == 0 ? 0.22 : 0.18).cgColor)
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    /// Icons composited straight onto a backdrop (no frames), so translucent plates show what is behind them.
    /// Rows are styles, columns are apps. An optional reference image is placed on the left.
    static func backdropSheet(rows: [[CGImage]], rowLabels: [String], columnLabels: [String], backdrop: Backdrop,
                              title: String, reference: CGImage? = nil, iconSize: Int = 140) -> CGImage {
        let pad = 22, labelW = 150, headerH = 110
        let cols = rows.first?.count ?? 0
        let gridW = labelW + cols * (iconSize + pad)
        let gridH = headerH + rows.count * (iconSize + pad) + pad
        let refW = reference.map { Int(Double($0.width) * Double(gridH - 2 * pad) / Double($0.height)) } ?? 0
        let w = pad * 2 + gridW + (reference == nil ? 0 : refW + pad)
        let h = gridH
        var bmp = Bitmap(width: w, height: h)
        let darkText = backdrop == .light
        let fg = darkText ? NSColor(white: 0.1, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        bmp.withContext { ctx in
            let x0 = pad + (reference == nil ? 0 : refW + pad)
            paint(backdrop, in: ctx, rect: CGRect(x: 0, y: 0, width: w, height: h))
            if let reference {
                ctx.interpolationQuality = .high
                ctx.draw(reference, in: CGRect(x: pad, y: pad, width: refW, height: h - 2 * pad))
            }
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            func text(_ s: String, _ x: Int, _ yTop: Int, size: CGFloat, weight: NSFont.Weight = .semibold, center: Int? = nil) {
                let shadow = NSShadow()
                shadow.shadowColor = darkText ? .clear : NSColor(white: 0, alpha: 0.45); shadow.shadowBlurRadius = 3
                let attr: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: fg, .shadow: shadow]
                let str = NSAttributedString(string: s, attributes: attr)
                let sz = str.size()
                let xx = center.map { $0 - Int(sz.width) / 2 } ?? x
                str.draw(at: NSPoint(x: CGFloat(xx), y: CGFloat(h - yTop) - sz.height))
            }
            text(title, x0, pad, size: 28, weight: .bold)
            for (c, label) in columnLabels.enumerated() {
                let cx = x0 + labelW + c * (iconSize + pad) + iconSize / 2
                text(label, 0, headerH - 34, size: 15, center: cx)
            }
            for (r, row) in rows.enumerated() {
                let yTop = headerH + r * (iconSize + pad)
                text(rowLabels[r], x0, yTop + iconSize / 2 - 11, size: 17)
                for (c, img) in row.enumerated() {
                    ctx.interpolationQuality = .high
                    ctx.draw(img, in: CGRect(x: x0 + labelW + c * (iconSize + pad), y: h - yTop - iconSize, width: iconSize, height: iconSize))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        return bmp.makeCGImage()
    }
}

public extension PreviewSheet {
    /// A photo with its palette as swatches below (for photo theme sheets).
    static func paletteBanner(photo: CGImage, theme: PhotoTheme, width: Int = 420) -> CGImage {
        let ph = Int(Double(width) * Double(photo.height) / Double(max(photo.width, 1)))
        let sw = 70, gap = 16
        let h = ph + gap + sw + gap + 30
        var bmp = Bitmap(width: width, height: h)
        bmp.withContext { ctx in
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: h - ph, width: width, height: ph), cornerWidth: 18, cornerHeight: 18, transform: nil))
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(photo, in: CGRect(x: 0, y: h - ph, width: width, height: ph))
            ctx.restoreGState()
            let n = theme.palette.count
            let w = (width - (n - 1) * 10) / max(n, 1)
            for (i, c) in theme.colors.enumerated() {
                let r = CGRect(x: i * (w + 10), y: h - ph - gap - sw, width: w, height: sw)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
                ctx.setFillColor(c.cgColor); ctx.fillPath()
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
                ctx.setStrokeColor(RGBA(1, 1, 1, 0.6).cgColor); ctx.setLineWidth(2); ctx.strokePath()
            }
            // Accent → gradient bar.
            let bar = CGRect(x: 0, y: 6, width: width, height: 22)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 11, cornerHeight: 11, transform: nil)); ctx.clip()
            let g = theme.gradientColors
            ctx.drawLinearGradient(IconRenderer.gradient([(0, g.first ?? .white), (0.5, theme.accentColor), (1, g.last ?? .black)]),
                                   start: CGPoint(x: 0, y: 0), end: CGPoint(x: width, y: 0), options: [])
            ctx.restoreGState()
        }
        return bmp.makeCGImage()
    }

    /// The original photo (with the part that is used) above the Dock-like strip of mosaic icons.
    static func mosaicSheet(photo: CGImage, count: Int, strip: CGImage, title: String) -> CGImage {
        let pad = 28, titleH = 64
        let w = strip.width + pad * 2
        let pw = strip.width, ph = Int(Double(pw) * Double(photo.height) / Double(max(photo.width, 1)))
        let h = titleH + ph + pad + strip.height + pad
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            paint(.dark, in: ctx, rect: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high
            let prect = CGRect(x: pad, y: pad + strip.height + pad, width: pw, height: ph)
            ctx.saveGState(); ctx.setAlpha(0.45); ctx.draw(photo, in: prect); ctx.restoreGState()
            // Highlight the part of the photo that the icons use.
            let crop = Mosaic.cropRect(imageWidth: photo.width, imageHeight: photo.height, count: count)
            let k = Double(pw) / Double(photo.width)
            let used = CGRect(x: prect.minX + crop.minX * k, y: prect.maxY - crop.maxY * k, width: crop.width * k, height: crop.height * k)
            if let part = photo.cropping(to: crop) { ctx.draw(part, in: used) }
            ctx.setStrokeColor(RGBA(1, 1, 1, 0.9).cgColor); ctx.setLineWidth(2); ctx.stroke(used)
            ctx.draw(strip, in: CGRect(x: pad, y: pad, width: strip.width, height: strip.height))
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 26, weight: .bold),
                                                           .foregroundColor: NSColor(white: 0.97, alpha: 1)])
                .draw(at: NSPoint(x: pad, y: h - titleH + 14))
            NSGraphicsContext.restoreGraphicsState()
        }
        return bmp.makeCGImage()
    }
}
