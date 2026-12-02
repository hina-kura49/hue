import Foundation
import CoreGraphics
import ImageIO
import AppKit
import CryptoKit
import UniformTypeIdentifiers

/// User-imported images (PNG, JPEG, HEIC, SVG, ICNS, TIFF…), normalized to PNG and kept in
/// `~/Library/Application Support/Hue/custom-images`. Used for per-app icons and widget photos/backgrounds.
public final class CustomImageStore: @unchecked Sendable {
    public static let shared = CustomImageStore()

    public let directory: URL
    /// Longest side of the stored PNG. Icons are drawn at up to 1024 px.
    public static let maxPixels = 1024
    public static let importTypes: [UTType] = [.png, .jpeg, .heic, .heif, .svg, .icns, .tiff, .gif, .bmp, .webP]

    private let lock = NSLock()
    private var cache: [String: CGImage] = [:]

    public init(directory: URL = IconStore.defaultDirectory.appendingPathComponent("custom-images", isDirectory: true)) {
        self.directory = directory
    }

    public enum ImportError: LocalizedError {
        case unreadable(String)
        public var errorDescription: String? {
            switch self {
            case .unreadable(let name): L("Hue can't read “\(name)” as an image. Use PNG, JPEG, HEIC, SVG or ICNS.")
            }
        }
    }

    /// Reads an image file and stores a normalized PNG copy. Returns the stored file name (content hash), so
    /// importing the same picture twice reuses one file.
    @discardableResult
    public func importImage(at url: URL, maxPixels: Int = CustomImageStore.maxPixels) throws -> String {
        guard let image = Self.load(url) else { throw ImportError.unreadable(url.lastPathComponent) }
        return try store(image, maxPixels: maxPixels)
    }

    public func store(_ image: CGImage) throws -> String { try store(image, maxPixels: Self.maxPixels) }

    /// Stores `image` scaled to at most `maxPixels` on its longest side (photos for mosaics keep more detail).
    public func store(_ image: CGImage, maxPixels: Int) throws -> String {
        let scaled = Self.scaledToFit(image, maxPixels: maxPixels)
        let rep = NSBitmapImageRep(cgImage: scaled)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw ImportError.unreadable("image") }
        let name = SHA256.hash(data: png).prefix(10).map { String(format: "%02x", $0) }.joined() + ".png"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let dest = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dest.path) { try png.write(to: dest, options: .atomic) }
        lock.lock(); cache[name] = scaled; lock.unlock()
        return name
    }

    public func url(for name: String) -> URL { directory.appendingPathComponent((name as NSString).lastPathComponent) }

    public func image(named name: String) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[name] { return c }
        guard let img = readPNG(at: url(for: name)) else { return nil }
        cache[name] = img
        return img
    }

    public func pngData(named name: String) -> Data? { try? Data(contentsOf: url(for: name)) }

    public func remove(_ name: String) {
        lock.lock(); cache[name] = nil; lock.unlock()
        try? FileManager.default.removeItem(at: url(for: name))
    }

    // MARK: Loading and scaling

    /// Decodes any supported file. Bitmaps go through ImageIO (largest frame); vector and icon formats
    /// (SVG, ICNS, PDF) through NSImage, rasterized at `maxPixels`.
    public static func load(_ url: URL) -> CGImage? {
        let ext = url.pathExtension.lowercased()
        if !["svg", "icns", "pdf"].contains(ext), let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            // Pick the largest frame (ICO/TIFF can hold several).
            var best: CGImage?
            for i in 0..<CGImageSourceGetCount(src) {
                if let img = CGImageSourceCreateImageAtIndex(src, i, nil), img.width * img.height > (best.map { $0.width * $0.height } ?? 0) {
                    best = img
                }
            }
            if let best { return best }
        }
        guard let ns = NSImage(contentsOf: url), ns.size.width > 0, ns.size.height > 0 else { return nil }
        let aspect = ns.size.width / ns.size.height
        let w = aspect >= 1 ? maxPixels : max(1, Int(Double(maxPixels) * aspect))
        let h = aspect >= 1 ? max(1, Int(Double(maxPixels) / aspect)) : maxPixels
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = g
            g.imageInterpolation = .high
            ns.draw(in: NSRect(x: 0, y: 0, width: w, height: h), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
        return bmp.makeCGImage()
    }

    /// Scales down (never up) so the longest side is at most `maxPixels`, keeping the aspect ratio.
    public static func scaledToFit(_ image: CGImage, maxPixels: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxPixels else { return Bitmap(cgImage: image, width: image.width, height: image.height).makeCGImage() }
        let k = Double(maxPixels) / Double(longest)
        let w = max(1, Int((Double(image.width) * k).rounded())), h = max(1, Int((Double(image.height) * k).rounded()))
        return Bitmap(cgImage: image, width: w, height: h).makeCGImage()
    }
}

/// Turns an imported image into a 1024-grid icon source that the normal style pipeline can restyle.
public enum CustomImageComposer {

    /// The rectangle (CG coordinates, origin bottom-left) an image of `imageSize` occupies when fitted into
    /// `box` with aspect ratio preserved and centered.
    public static func aspectFit(_ imageSize: CGSize, in box: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return box }
        let k = min(box.width / imageSize.width, box.height / imageSize.height)
        let w = imageSize.width * k, h = imageSize.height * k
        return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
    }

    /// True when a meaningful share of the image's border is transparent (a logo/cut-out rather than a photo).
    public static func hasTransparency(_ image: CGImage) -> Bool {
        let bmp = Bitmap(cgImage: image, width: 64, height: 64)
        var clear = 0, total = 0
        for i in 0..<64 {
            for (x, y) in [(i, 0), (i, 63), (0, i), (63, i)] {
                total += 1
                if bmp.alpha(x: x, y: y) < 200 { clear += 1 }
            }
        }
        return Double(clear) / Double(total) > 0.2
    }

    /// Builds the icon source.
    /// - `.fit`: the image inside the squircle body. Transparent images sit on a plate (white unless chosen)
    ///   with `padding`; opaque images fill the body (padding shrinks them onto the plate color).
    /// - `.glyph`: transparent images become the glyph directly (their alpha is the shape); opaque ones are put
    ///   full-bleed into the body so Hue's glyph separation can pull the subject off the background.
    public static func compose(_ image: CGImage, custom: CustomIcon, size: Int = 1024) -> CGImage {
        let body = IconRenderer.bodyRect(size: size)
        let path = IconRenderer.squirclePath(in: body)
        let transparent = hasTransparency(image)
        let pad = min(max(custom.padding, 0), 0.4)
        let imgSize = CGSize(width: image.width, height: image.height)
        var out = Bitmap(width: size, height: size)
        out.withContext { ctx in
            ctx.interpolationQuality = .high
            switch custom.mode {
            case .fit:
                let plate = custom.plate ?? (transparent ? .white : nil)
                ctx.saveGState()
                ctx.addPath(path); ctx.clip()
                if let plate {
                    ctx.setFillColor(plate.cgColor); ctx.fill(body)
                }
                if transparent || pad > 0.001 {
                    let box = body.insetBy(dx: body.width * pad, dy: body.height * pad)
                    ctx.draw(image, in: aspectFit(imgSize, in: box))
                } else {
                    // Opaque photo: fill the body (aspect-fill) so there are no empty bars.
                    let k = max(body.width / imgSize.width, body.height / imgSize.height)
                    let w = imgSize.width * k, h = imgSize.height * k
                    ctx.draw(image, in: CGRect(x: body.midX - w / 2, y: body.midY - h / 2, width: w, height: h))
                }
                ctx.restoreGState()
            case .glyph:
                if transparent {
                    let box = body.insetBy(dx: body.width * pad, dy: body.height * pad)
                    ctx.draw(image, in: aspectFit(imgSize, in: box))
                } else {
                    ctx.addPath(path); ctx.clip()
                    let k = max(body.width / imgSize.width, body.height / imgSize.height)
                    let w = imgSize.width * k, h = imgSize.height * k
                    ctx.draw(image, in: CGRect(x: body.midX - w / 2, y: body.midY - h / 2, width: w, height: h))
                }
            }
        }
        return out.makeCGImage()
    }
}
