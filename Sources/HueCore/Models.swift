import Foundation
import CoreGraphics

public enum HueInfo {
    /// Keep in sync with VERSION in scripts/make-app.sh.
    public static let version = "1.1.0"
}

/// An sRGB color with components in 0...1.
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    /// Parses "#rrggbb" or "rrggbb". Falls back to white on malformed input.
    public init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let v = UInt32(s, radix: 16) ?? 0xFFFFFF
        self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public var hex: String {
        String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    public var cgColor: CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
    }

    public func mixed(with other: RGBA, _ t: Double) -> RGBA {
        RGBA(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t, a + (other.a - a) * t)
    }

    public func scaled(_ k: Double) -> RGBA { RGBA(r * k, g * k, b * k, a) }

    public func withAlpha(_ a: Double) -> RGBA { RGBA(r, g, b, a) }

    public static let white = RGBA(1, 1, 1)
    public static let black = RGBA(0, 0, 0)

    /// Builds a color from hue/saturation/brightness (all 0...1).
    public static func hsb(_ h: Double, _ s: Double, _ v: Double) -> RGBA {
        let i = Int((h * 6).rounded(.down)) % 6
        let f = h * 6 - (h * 6).rounded(.down)
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return RGBA(v, t, p)
        case 1: return RGBA(q, v, p)
        case 2: return RGBA(p, v, t)
        case 3: return RGBA(p, q, v)
        case 4: return RGBA(t, p, v)
        default: return RGBA(v, p, q)
        }
    }
}

public enum IconStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    // `glass` keeps its raw value so records and theme files from 1.0 still decode; it is shown as "Metal".
    case original, tint, monochrome, duotone, clear, clearDark = "clear-dark", tinted, dark, glass
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .original: L("Original")
        case .tint: L("Tint")
        case .monochrome: L("Mono")
        case .duotone: L("Duotone")
        case .clear: L("Clear")
        case .clearDark: L("Clear Dark")
        case .tinted: L("Tinted")
        case .dark: L("Dark")
        case .glass: L("Metal")
        }
    }

    /// Styles drawn on a new plate (the glyph is separated from the icon's own background).
    public var usesPlate: Bool { [.clear, .clearDark, .tinted, .dark, .glass].contains(self) }

    /// What the primary color means for this style, or nil when the style ignores it.
    public var primaryColorLabel: String? {
        switch self {
        case .original, .monochrome, .clear, .dark: nil
        case .tint: L("Color")
        case .duotone: L("Shadows")
        case .clearDark: L("Glyph color")
        case .tinted: L("Tint")
        case .glass: L("Plate tint")
        }
    }
}

/// How one app icon should be restyled.
public struct IconSettings: Codable, Hashable, Sendable {
    public var style: IconStyle
    /// Tint color, duotone shadow color, Clear Dark glyph color, Tinted color, or Metal plate tint.
    public var primary: RGBA
    /// Duotone highlight color. Unused by the other styles.
    public var secondary: RGBA
    /// A user-imported image that replaces the app's own icon as the starting point (optional, added in 1.1).
    public var custom: CustomIcon?
    /// How the glyph is separated (from a recipe or the Tune panel). nil = automatic. Added in 1.2.
    public var tuning: GlyphTuning?
    /// Surface of the glass plate for Clear, Clear Dark and Tinted. nil = frosted. Added in 1.2.
    public var material: GlassMaterial?
    /// Image (in `CustomImageStore`) behind the glass for `material == .photo`.
    public var materialPhoto: String?
    /// This icon's slice of a photo mosaic. Takes precedence over the style's plate. Added in 1.2.
    public var mosaic: MosaicSlice?

    public init(style: IconStyle, primary: RGBA = RGBA(hex: "#5b8def"), secondary: RGBA = RGBA(hex: "#f2f2f2"),
                custom: CustomIcon? = nil, tuning: GlyphTuning? = nil, material: GlassMaterial? = nil,
                materialPhoto: String? = nil, mosaic: MosaicSlice? = nil) {
        self.style = style; self.primary = primary; self.secondary = secondary; self.custom = custom
        self.tuning = tuning; self.material = material; self.materialPhoto = materialPhoto; self.mosaic = mosaic
    }

    public static let original = IconSettings(style: .original)
}

/// An image the user imported for one app. The file lives in Hue's `custom-images` folder.
public struct CustomIcon: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        /// The image itself is the icon, fitted into the squircle.
        case fit
        /// The image is the glyph that the Clear, Clear Dark, Tinted, Dark and Metal styles put on their plate.
        case glyph
    }
    /// File name inside `CustomImageStore.directory` (a normalized PNG).
    public var file: String
    public var mode: Mode
    /// Empty space around the image, as a fraction of the icon body (0...0.4).
    public var padding: Double
    /// Plate behind a fitted image with transparency. nil = white for transparent images, none for opaque ones.
    public var plate: RGBA?

    public init(file: String, mode: Mode = .fit, padding: Double = 0.12, plate: RGBA? = nil) {
        self.file = file; self.mode = mode; self.padding = padding; self.plate = plate
    }
}
