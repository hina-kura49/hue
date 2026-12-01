import Foundation
import CoreGraphics

/// A one-click look applied to every selected app. Some themes derive colors from each icon.
public struct Theme: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let make: @Sendable (CGImage) -> IconSettings

    public static let original = Theme(id: "original", name: L("Original")) { _ in .original }

    public static let mono = Theme(id: "mono", name: L("Mono")) { _ in IconSettings(style: .monochrome) }

    /// Soft tint derived from each icon's own dominant hue, so apps stay recognizable.
    public static let pastel = Theme(id: "pastel", name: L("Pastel")) { img in
        let h = IconRenderer.dominantHue(img) ?? 0.62
        return IconSettings(style: .tint, primary: .hsb(h, 0.38, 0.92))
    }

    /// Dark terminal-style duotone (charcoal shadows, pale foreground).
    public static let ghosttyDark = Theme(id: "ghostty-dark", name: L("Ghostty Dark")) { _ in
        IconSettings(style: .duotone, primary: RGBA(hex: "#1d1f26"), secondary: RGBA(hex: "#d8dee9"))
    }

    /// iOS 26 / Tahoe "Clear": a see-through plate with a frosted white glyph.
    public static let clear = Theme(id: "clear", name: L("Clear")) { _ in
        IconSettings(style: .clear, primary: .white)
    }

    /// "Clear" on a dark translucent plate.
    public static let clearDark = Theme(id: "clear-dark", name: L("Clear Dark")) { _ in
        IconSettings(style: .clearDark, primary: .white)
    }

    /// The default color of the Tinted theme (a warm amber that reads on blue wallpapers, light and dark).
    /// Pick another per app in the inspector.
    public static let tintedColor = RGBA(hex: "#ffb340")

    /// "Clear" with the glyph and rim in one color.
    public static let tinted = Theme(id: "tinted", name: L("Tinted")) { _ in
        IconSettings(style: .tinted, primary: tintedColor)
    }

    /// Original-colored glyphs on a dark plate.
    public static let dark = Theme(id: "dark", name: L("Dark")) { _ in IconSettings(style: .dark) }

    /// 1.0's "Glass": an opaque, polished plate in the icon's own colors.
    public static let metal = Theme(id: "metal", name: L("Metal")) { _ in
        IconSettings(style: .glass, primary: .white)
    }

    public static let all: [Theme] = [.original, .mono, .pastel, .ghosttyDark, .clear, .clearDark, .tinted, .dark, .metal]

    /// Theme IDs from 1.0 that were renamed.
    static let renamed = ["glass": "metal", "tinted-glass": "tinted"]

    public static func named(_ id: String) -> Theme? {
        if let (pid, variant) = PhotoTheme.parseThemeID(id) { return PhotoThemeStore.shared.theme(id: pid)?.theme(variant) }
        if let m = id.hasPrefix("glass-") ? GlassMaterial(rawValue: String(id.dropFirst(6))) : nil { return glass(m) }
        let id = renamed[id] ?? id
        return all.first { $0.id == id }
    }

    /// "Make everything glass": Clear with the chosen material.
    public static func glass(_ material: GlassMaterial, photo: String? = nil) -> Theme {
        Theme(id: "glass-\(material.rawValue)", name: String(localized: "\(material.label) glass")) { _ in
            IconSettings(style: .clear, primary: .white, material: material, materialPhoto: material == .photo ? photo : nil)
        }
    }
}
