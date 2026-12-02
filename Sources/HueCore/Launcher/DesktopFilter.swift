import Foundation
import CoreGraphics
import CoreImage

/// An optional layer just above the desktop picture that shows the picture with an effect (dimmed, tinted,
/// blurred or frosted), so launcher icons stand out. It is only Hue's own window: the desktop picture and the
/// system settings are never changed, and the layer disappears when Hue quits.
public struct DesktopFilter: Codable, Hashable, Sendable {
    public enum Effect: String, Codable, CaseIterable, Sendable, Identifiable {
        case none, dim, tint, blur, frost
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .none: L("None")
            case .dim: L("Dim")
            case .tint: L("Tint")
            case .blur: L("Blur")
            case .frost: L("Clear glass")
            }
        }
    }

    public var effect: Effect
    /// 0…1.
    public var strength: Double
    /// Tint color; nil follows the Hue theme's accent.
    public var tint: RGBA?

    public init(effect: Effect = .none, strength: Double = 0.5, tint: RGBA? = nil) {
        self.effect = effect; self.strength = min(max(strength, 0), 1); self.tint = tint
    }

    private enum CodingKeys: String, CodingKey { case effect, strength, tint }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        effect = (try? c.decodeIfPresent(Effect.self, forKey: .effect)) ?? Effect.none
        strength = min(max(try c.decodeIfPresent(Double.self, forKey: .strength) ?? 0.5, 0), 1)
        tint = try c.decodeIfPresent(RGBA.self, forKey: .tint)
    }

    public var isActive: Bool { effect != .none }
}

public enum DesktopFilterRenderer {
    static let ci = CIContext(options: [.workingColorSpace: Bitmap.colorSpace, .outputColorSpace: Bitmap.colorSpace])

    /// The desktop picture scaled to fill `width`×`height` pixels (centered, cropped), with the effect applied.
    /// `tint` is used for `.tint` when the filter has no color of its own.
    public static func render(_ wallpaper: CGImage, width: Int, height: Int, filter: DesktopFilter, tint: RGBA) -> CGImage? {
        let W = CGFloat(width), H = CGFloat(height)
        let src = CIImage(cgImage: wallpaper)
        let k = max(W / src.extent.width, H / src.extent.height)
        let scaled = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let filled = scaled.transformed(by: CGAffineTransform(translationX: (W - scaled.extent.width) / 2 - scaled.extent.minX,
                                                              y: (H - scaled.extent.height) / 2 - scaled.extent.minY))
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        let s = CGFloat(filter.strength)
        // Blur radii are tuned for a 1440-pixel-high picture and scale with the size.
        let unit = H / 1440
        func color(_ c: RGBA, alpha: CGFloat) -> CIImage {
            CIImage(color: CIColor(red: c.r, green: c.g, blue: c.b, alpha: alpha)).cropped(to: canvas)
        }
        func blurred(_ sigma: CGFloat) -> CIImage { filled.clampedToExtent().applyingGaussianBlur(sigma: sigma * unit).cropped(to: canvas) }

        let out: CIImage
        switch filter.effect {
        case .none:
            out = filled
        case .dim:
            out = color(RGBA(0, 0, 0), alpha: 0.12 + 0.6 * s).composited(over: filled)
        case .tint:
            let c = filter.tint ?? tint
            let washed = filled.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - 0.35 * s])
            out = color(c, alpha: 0.1 + 0.35 * s).composited(over: washed)
        case .blur:
            out = blurred(3 + 45 * s)
        case .frost:
            let frosted = blurred(18 + 36 * s)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25, kCIInputBrightnessKey: 0.03])
            out = color(RGBA(1, 1, 1), alpha: 0.06 + 0.16 * s).composited(over: frosted)
        }
        return ci.createCGImage(out.cropped(to: canvas), from: canvas)
    }
}
