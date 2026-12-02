import Foundation
import CoreGraphics

/// Estimates how well an icon's glyph can be separated for the see-through styles (Clear, Clear Dark,
/// Tinted). Those styles keep only the glyph's shape, so icons with busy backgrounds, scattered fragments or
/// hairline strokes come out as noise or as an almost invisible outline.
public struct GlassQuality: Hashable, Sendable {
    /// 0 (will look bad) ... 1 (clean glyph).
    public var score: Double
    /// How the glyph was found: "extracted", "shaped", "segmented" or "inset".
    public var method: String
    /// Share of the icon covered by the glyph.
    public var coverage: Double
    /// Number of separate glyph pieces (ignoring specks).
    public var fragments: Int
    /// Share of glyph pixels on its edge: high for hairline strokes.
    public var edgeRatio: Double
    /// Spread of the glyph's brightness: high for photographic or many-colored glyphs.
    public var colorVariance: Double
    /// Short reasons, for the inspector.
    public var reasons: [String]

    /// Below this, Hue warns and skips the app when applying a Clear theme to many apps.
    public static let threshold = 0.5
    public var isLow: Bool { score < Self.threshold }

    /// Styles where only the glyph's shape survives.
    public static func matters(for style: IconStyle) -> Bool { [.clear, .clearDark, .tinted].contains(style) }

    public static var advice: String { L("Clear styles may not look good for this app — try Tint or Mono, or import your own image.") }

    /// Analyzes `source` at a small size (fast enough to run for every installed app).
    /// With `tuning` (from a recipe or the Tune panel), the glyph is separated the way a person checked by
    /// eye, so the score trusts it more: the base score is higher and every penalty counts half.
    public static func assess(_ source: CGImage, size: Int = 256, vision: Bool = IconRenderer.useVision,
                              tuning: GlyphTuning? = nil) -> GlassQuality {
        let tuning = tuning?.isDefault == true ? nil : tuning
        let (glyph, kind) = IconRenderer.extractGlyph(Bitmap(cgImage: source, width: size, height: size), vision: vision, tuning: tuning)
        return assess(glyph: glyph, kind: kind, tuned: tuning != nil)
    }

    static func assess(glyph: Bitmap, kind: IconRenderer.GlyphKind, tuned: Bool = false) -> GlassQuality {
        let w = glyph.width, h = glyph.height
        var reasons: [String] = []
        // Method: how trustworthy the separation is.
        var score: Double
        switch kind {
        case .extracted, .tuned: score = 1
        case .shaped: score = 0.9
        case .segmented: score = 0.6; reasons.append(L("busy background (separated by Vision)"))
        case .inset: score = 0.2; reasons.append(L("background too busy to separate the glyph"))
        }

        // Solid mask, coverage and edge pixels.
        var mask = [Bool](repeating: false, count: w * h)
        var filled = 0
        for i in 0..<(w * h) where glyph.pixels[i * 4 + 3] > 128 { mask[i] = true; filled += 1 }
        let coverage = Double(filled) / Double(w * h)
        var edge = 0
        for y in 0..<h { for x in 0..<w where mask[y * w + x] {
            if x == 0 || y == 0 || x == w - 1 || y == h - 1 || !mask[y * w + x - 1] || !mask[y * w + x + 1]
                || !mask[(y - 1) * w + x] || !mask[(y + 1) * w + x] { edge += 1 }
        }}
        let edgeRatio = filled > 0 ? Double(edge) / Double(filled) : 1

        // Connected pieces (4-neighborhood), ignoring specks smaller than 0.02% of the icon.
        let speck = max(3, w * h / 5000)
        var seen = [Bool](repeating: false, count: w * h)
        var fragments = 0, speckPixels = 0
        var stack: [Int] = []
        for start in 0..<(w * h) where mask[start] && !seen[start] {
            var area = 0
            stack.append(start); seen[start] = true
            while let i = stack.popLast() {
                area += 1
                let x = i % w, y = i / w
                if x > 0, mask[i - 1], !seen[i - 1] { seen[i - 1] = true; stack.append(i - 1) }
                if x < w - 1, mask[i + 1], !seen[i + 1] { seen[i + 1] = true; stack.append(i + 1) }
                if y > 0, mask[i - w], !seen[i - w] { seen[i - w] = true; stack.append(i - w) }
                if y < h - 1, mask[i + w], !seen[i + w] { seen[i + w] = true; stack.append(i + w) }
            }
            if area >= speck { fragments += 1 } else { speckPixels += area }
        }

        // Brightness spread of the glyph (only meaningful for separated glyphs).
        var sum = 0.0, sum2 = 0.0, n = 0.0
        for i in stride(from: 0, to: w * h, by: 3) where mask[i] {
            let c = glyph.color(x: i % w, y: i / w)
            let l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
            sum += l; sum2 += l * l; n += 1
        }
        let variance = n > 0 ? max(0, sum2 / n - (sum / n) * (sum / n)) : 0

        // A tuned separation was checked by a person: penalties count half.
        func penalty(_ f: Double) -> Double { tuned ? 1 - (1 - f) / 2 : f }
        if tuned && kind != .inset {
            if kind == .segmented { score = penalty(score) }
            reasons.insert(L("tuned by a recipe"), at: 0)
        }
        if kind != .inset {
            if coverage < 0.02 { score *= penalty(0.5); reasons.append(L("glyph is tiny")) }
            else if coverage > 0.45 { score *= penalty(0.6); reasons.append(L("glyph fills most of the icon")) }
            if fragments > 12 { score *= penalty(0.55); reasons.append(L("glyph is broken into \(fragments) pieces")) }
            else if fragments > 6 { score *= penalty(0.8); reasons.append(L("glyph has many pieces")) }
            if filled > 0, Double(speckPixels) / Double(filled) > 0.08 { score *= penalty(0.75); reasons.append(L("noisy edges")) }
            if edgeRatio > 0.45 { score *= penalty(0.6); reasons.append(L("hairline strokes turn faint in Clear")) }
            else if edgeRatio > 0.3 { score *= penalty(0.85) }
            if variance > 0.06 { score *= penalty(0.75); reasons.append(L("many colors or shading are lost in Clear")) }
        }
        let methodName: String
        switch kind {
        case .extracted: methodName = "extracted"
        case .shaped: methodName = "shaped"
        case .segmented: methodName = "segmented"
        case .inset: methodName = "inset"
        case .tuned: methodName = "recipe"
        }
        return GlassQuality(score: min(max(score, 0), 1), method: methodName, coverage: coverage, fragments: fragments,
                            edgeRatio: edgeRatio, colorVariance: variance, reasons: reasons)
    }
}
