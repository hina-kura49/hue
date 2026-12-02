import Foundation
import CoreGraphics
import AppKit

/// One icon's part of a photo mosaic: icon `index` of `count` shows the matching vertical slice of the photo.
public struct MosaicSlice: Codable, Hashable, Sendable {
    /// Photo file in `CustomImageStore`.
    public var file: String
    public var index: Int
    public var count: Int
    public init(file: String, index: Int, count: Int) { self.file = file; self.index = index; self.count = count }
}

/// Slices one photo across a row of icons so the Dock (or any ordered set of apps) shows the whole picture.
public enum Mosaic {
    /// Photos for mosaics and photo glass keep more detail than icon images.
    public static let maxPhotoPixels = 4096
    public static let maxIcons = 40

    /// The centered part of an image (pixel coordinates, top-left origin) that fills a strip of `count` squares.
    public static func cropRect(imageWidth: Int, imageHeight: Int, count: Int) -> CGRect {
        let n = Double(max(count, 1))
        let w = Double(imageWidth), h = Double(imageHeight)
        if w / h > n {  // Wider than the strip: crop the sides.
            let cw = h * n
            return CGRect(x: ((w - cw) / 2).rounded(.down), y: 0, width: cw.rounded(.down), height: h)
        }
        let ch = w / n  // Taller: crop top and bottom.
        return CGRect(x: 0, y: ((h - ch) / 2).rounded(.down), width: w, height: max(1, ch.rounded(.down)))
    }

    /// Integral, gap-free slices of the crop: slice i ends exactly where slice i + 1 starts.
    public static func slices(imageWidth: Int, imageHeight: Int, count: Int) -> [CGRect] {
        let n = max(count, 1)
        let crop = cropRect(imageWidth: imageWidth, imageHeight: imageHeight, count: n)
        let edges = (0...n).map { i in (crop.minX + crop.width * Double(i) / Double(n)).rounded() }
        return (0..<n).map { i in CGRect(x: edges[i], y: crop.minY, width: edges[i + 1] - edges[i], height: crop.height) }
    }

    public static func slice(_ image: CGImage, index: Int, count: Int) -> CGImage? {
        let rects = slices(imageWidth: image.width, imageHeight: image.height, count: count)
        guard rects.indices.contains(index) else { return nil }
        return image.cropping(to: rects[index])
    }

    /// Settings for an ordered list of apps: each gets its slice, drawn as a photo plate with a white glass glyph.
    public static func settings(photo file: String, count: Int, base: IconSettings? = nil) -> [IconSettings] {
        (0..<count).map { i in
            var s = base ?? IconSettings(style: .clear, primary: .white)
            s.style = .clear; s.primary = .white
            s.mosaic = MosaicSlice(file: file, index: i, count: count)
            s.material = nil; s.materialPhoto = nil
            return s
        }
    }

    /// A Dock-like strip of the rendered icons for previews.
    public static func strip(_ icons: [CGImage], iconSize: Int = 128, gap: Int = 6, backdrop: PreviewSheet.Backdrop? = .wallpaper,
                             padding: Int = 18) -> CGImage {
        let n = max(icons.count, 1)
        let w = padding * 2 + n * iconSize + (n - 1) * gap, h = padding * 2 + iconSize
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            if let backdrop { PreviewSheet.paint(backdrop, in: ctx, rect: CGRect(x: 0, y: 0, width: w, height: h)) }
            ctx.interpolationQuality = .high
            for (i, img) in icons.enumerated() {
                ctx.draw(img, in: CGRect(x: padding + i * (iconSize + gap), y: padding, width: iconSize, height: iconSize))
            }
        }
        return bmp.makeCGImage()
    }
}

/// Reads the order of apps in the Dock (read-only) from the `com.apple.dock` preferences.
public enum DockOrder {
    public struct Tile: Equatable, Sendable {
        public var bundleID: String?
        public var path: String?
        public init(bundleID: String?, path: String?) { self.bundleID = bundleID; self.path = path }
    }

    /// Parses the `persistent-apps` array.
    public static func parse(_ value: Any?) -> [Tile] {
        guard let items = value as? [Any] else { return [] }
        return items.compactMap { item in
            guard let dict = item as? [String: Any], let tile = dict["tile-data"] as? [String: Any] else { return nil }
            let bundleID = tile["bundle-identifier"] as? String
            var path: String?
            if let file = tile["file-data"] as? [String: Any], let s = file["_CFURLString"] as? String {
                path = URL(string: s).map { $0.isFileURL ? $0.path : s } ?? s
                if path?.hasSuffix("/") == true { path?.removeLast() }
            }
            return bundleID == nil && path == nil ? nil : Tile(bundleID: bundleID, path: path)
        }
    }

    /// The Dock's apps, or an empty list when the preferences can't be read. Never writes anything.
    public static func read() -> [Tile] {
        parse(CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString))
    }

    /// Splits `apps` into those in the Dock (in Dock order) and the rest (alphabetical).
    public static func order(_ apps: [AppEntry], tiles: [Tile]) -> (inDock: [AppEntry], rest: [AppEntry]) {
        var used = Set<String>()
        var inDock: [AppEntry] = []
        for t in tiles {
            let match = apps.first { a in
                !used.contains(a.path) && ((t.path != nil && (a.path == t.path || a.url.resolvingSymlinksInPath().path == t.path))
                                           || (t.bundleID != nil && a.bundleID == t.bundleID))
            }
            if let m = match { inDock.append(m); used.insert(m.path) }
        }
        let rest = apps.filter { !used.contains($0.path) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return (inDock, rest)
    }
}

/// Procedural sample photos for tests, demos and promo images (no one else's pictures).
public enum SamplePhotos {
    public enum Kind: String, CaseIterable, Sendable { case dusk, lagoon, bloom }

    public static func render(_ kind: Kind, width: Int = 1600, height: Int = 600) -> CGImage {
        var bmp = Bitmap(width: width, height: height)
        let W = CGFloat(width), H = CGFloat(height)
        bmp.withContext { ctx in
            func grad(_ stops: [(CGFloat, String)], from: CGPoint, to: CGPoint) {
                ctx.drawLinearGradient(IconRenderer.gradient(stops.map { ($0.0, RGBA(hex: $0.1)) }), start: from, end: to,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            func ridge(_ base: CGFloat, _ amp: CGFloat, _ freq: CGFloat, _ phase: CGFloat, _ color: String) {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: 0, y: 0))
                for x in stride(from: CGFloat(0), through: W, by: 8) {
                    let y = base + amp * (sin(x / W * freq + phase) * 0.6 + sin(x / W * freq * 2.7 + phase * 1.3) * 0.4)
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                p.addLine(to: CGPoint(x: W, y: 0)); p.closeSubpath()
                ctx.addPath(p); ctx.setFillColor(RGBA(hex: color).cgColor); ctx.fillPath()
            }
            switch kind {
            case .dusk:
                grad([(0, "#1b1846"), (0.45, "#6a3b8f"), (0.75, "#f0756a"), (1, "#ffc77a")], from: CGPoint(x: 0, y: H), to: CGPoint(x: 0, y: H * 0.25))
                ctx.setFillColor(RGBA(hex: "#ffe3a3").cgColor)
                ctx.fillEllipse(in: CGRect(x: W * 0.62, y: H * 0.28, width: H * 0.26, height: H * 0.26))
                ridge(H * 0.36, H * 0.08, 9, 0.4, "#5a2f6e")
                ridge(H * 0.24, H * 0.07, 13, 2.1, "#3a1f52")
                ridge(H * 0.12, H * 0.05, 7, 4.0, "#1e1233")
            case .lagoon:
                grad([(0, "#8fd3f4"), (0.55, "#d7f3f5"), (1, "#f6e7c8")], from: CGPoint(x: 0, y: H), to: CGPoint(x: 0, y: H * 0.45))
                ridge(H * 0.48, H * 0.03, 5, 1.0, "#2bb3b1")
                ridge(H * 0.36, H * 0.025, 11, 0.2, "#118a9a")
                ridge(H * 0.20, H * 0.02, 17, 3.0, "#e9d3a6")
                ctx.setFillColor(RGBA(hex: "#ffffff").withAlpha(0.8).cgColor)
                for (x, y, r) in [(0.18, 0.78, 0.05), (0.24, 0.80, 0.04), (0.71, 0.84, 0.045), (0.77, 0.82, 0.035)] {
                    ctx.fillEllipse(in: CGRect(x: W * x, y: H * y, width: H * r * 2.4, height: H * r))
                }
            case .bloom:
                grad([(0, "#fbd3e9"), (1, "#bb377d")], from: CGPoint(x: 0, y: H), to: CGPoint(x: W, y: 0))
                for i in 0..<9 {
                    let cx = W * (0.08 + 0.11 * CGFloat(i)), cy = H * (0.35 + 0.3 * sin(CGFloat(i) * 1.7))
                    let r = H * (0.12 + 0.05 * cos(CGFloat(i) * 2.3))
                    for petal in 0..<6 {
                        let a = CGFloat(petal) * .pi / 3 + CGFloat(i)
                        ctx.setFillColor(RGBA(hex: i % 2 == 0 ? "#ff8fb1" : "#ffd1dc").withAlpha(0.85).cgColor)
                        ctx.fillEllipse(in: CGRect(x: cx + cos(a) * r * 0.6 - r * 0.45, y: cy + sin(a) * r * 0.6 - r * 0.45, width: r * 0.9, height: r * 0.9))
                    }
                    ctx.setFillColor(RGBA(hex: "#ffd36e").cgColor)
                    ctx.fillEllipse(in: CGRect(x: cx - r * 0.25, y: cy - r * 0.25, width: r * 0.5, height: r * 0.5))
                }
            }
        }
        return bmp.makeCGImage()
    }
}
