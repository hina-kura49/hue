import Foundation
import CoreGraphics
import AppKit

/// A square-or-rectangular RGBA8 bitmap (sRGB, premultiplied alpha, row 0 = top).
/// All per-pixel transforms run on the CPU so output is deterministic.
public struct Bitmap: Equatable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    public init(width: Int, height: Int) {
        self.width = width; self.height = height
        pixels = [UInt8](repeating: 0, count: width * height * 4)
    }

    /// Rasterizes `image` scaled to fill width x height.
    public init(cgImage image: CGImage, width: Int, height: Int) {
        self.init(width: width, height: height)
        withContext { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// Runs `body` with a CGContext backed by this bitmap's pixels (origin bottom-left, as usual for CG).
    public mutating func withContext(_ body: (CGContext) -> Void) {
        let w = width, h = height
        pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: Bitmap.colorSpace, bitmapInfo: Bitmap.bitmapInfo)
            else { return }
            body(ctx)
            ctx.flush()
        }
    }

    public func makeCGImage() -> CGImage {
        var copy = self
        var out: CGImage!
        copy.withContext { out = $0.makeImage() }
        return out
    }

    public func alpha(x: Int, y: Int) -> UInt8 { pixels[(y * width + x) * 4 + 3] }

    /// Unpremultiplied color at (x, y), row 0 = top.
    public func color(x: Int, y: Int) -> RGBA {
        let i = (y * width + x) * 4
        let a = Double(pixels[i + 3])
        guard a > 0 else { return RGBA(0, 0, 0, 0) }
        return RGBA(Double(pixels[i]) / a, Double(pixels[i + 1]) / a, Double(pixels[i + 2]) / a, a / 255)
    }
}

public extension NSImage {
    /// Rasterizes the best representation of this image into a size x size CGImage.
    func squareCGImage(size: Int) -> CGImage {
        var bmp = Bitmap(width: size, height: size)
        bmp.withContext { ctx in
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = g
            g.imageInterpolation = .high
            self.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
        return bmp.makeCGImage()
    }

    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

public func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "Hue", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    try data.write(to: url, options: .atomic)
}

public func readPNG(at url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}
