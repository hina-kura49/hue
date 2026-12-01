import Foundation
import CoreGraphics
import ImageIO
import AppKit
import CryptoKit

// MARK: - Palette extraction

/// Extracts a small color palette from a picture. Deterministic: the same image always gives the same colors
/// in the same order (median cut, refined by a few k-means passes, sorted by how much of the picture each covers).
public enum Palette {
    public static let sampleSize = 96

    public struct Swatch: Hashable, Sendable {
        public var color: RGBA
        /// Share of the sampled pixels (0...1).
        public var share: Double
    }

    public static func extract(_ image: CGImage, count: Int = 5) -> [RGBA] { swatches(image, count: count).map(\.color) }

    public static func swatches(_ image: CGImage, count: Int = 5) -> [Swatch] {
        let k = min(max(count, 1), 8)
        let bmp = Bitmap(cgImage: image, width: sampleSize, height: sampleSize)
        var px: [SIMD3<Int32>] = []
        px.reserveCapacity(sampleSize * sampleSize)
        for i in stride(from: 0, to: bmp.pixels.count, by: 4) {
            let a = Int32(bmp.pixels[i + 3])
            guard a > 128 else { continue }
            px.append(SIMD3(min(255, Int32(bmp.pixels[i]) * 255 / a), min(255, Int32(bmp.pixels[i + 1]) * 255 / a),
                            min(255, Int32(bmp.pixels[i + 2]) * 255 / a)))
        }
        guard !px.isEmpty else { return [] }

        // Median cut: split the box with the widest channel range (weighted by size) at its median.
        var boxes: [[Int]] = [Array(px.indices)]
        func range(_ box: [Int]) -> (channel: Int, span: Int32) {
            var lo = SIMD3<Int32>(repeating: 255), hi = SIMD3<Int32>(repeating: 0)
            for i in box { lo = pointwiseMin(lo, px[i]); hi = pointwiseMax(hi, px[i]) }
            let d = hi &- lo
            if d.x >= d.y && d.x >= d.z { return (0, d.x) }
            return d.y >= d.z ? (1, d.y) : (2, d.z)
        }
        while boxes.count < k {
            var best = -1, bestScore: Int64 = 0
            for (n, box) in boxes.enumerated() where box.count > 1 {
                let score = Int64(range(box).span) * Int64(box.count)
                if score > bestScore { bestScore = score; best = n }
            }
            guard best >= 0 else { break }
            let box = boxes[best]
            let ch = range(box).channel
            // Total order (channel, then r, g, b, then index) keeps the split identical on every run.
            let sorted = box.sorted { a, b in
                let pa = px[a], pb = px[b]
                if pa[ch] != pb[ch] { return pa[ch] < pb[ch] }
                if pa.x != pb.x { return pa.x < pb.x }
                if pa.y != pb.y { return pa.y < pb.y }
                if pa.z != pb.z { return pa.z < pb.z }
                return a < b
            }
            let mid = sorted.count / 2
            boxes[best] = Array(sorted[..<mid])
            boxes.append(Array(sorted[mid...]))
        }

        // k-means refinement from the box means (fixed number of passes, ties go to the lower index).
        var centers: [SIMD3<Double>] = boxes.map { box in
            var s = SIMD3<Double>(repeating: 0)
            for i in box { s += SIMD3(Double(px[i].x), Double(px[i].y), Double(px[i].z)) }
            return s / Double(box.count)
        }
        var assign = [Int](repeating: 0, count: px.count)
        for _ in 0..<6 {
            for (i, p) in px.enumerated() {
                let v = SIMD3(Double(p.x), Double(p.y), Double(p.z))
                var bi = 0, bd = Double.infinity
                for (c, center) in centers.enumerated() {
                    let d = v - center
                    let dd = (d * d).sum()
                    if dd < bd { bd = dd; bi = c }
                }
                assign[i] = bi
            }
            var sums = [SIMD3<Double>](repeating: .zero, count: centers.count)
            var counts = [Int](repeating: 0, count: centers.count)
            for (i, p) in px.enumerated() { sums[assign[i]] += SIMD3(Double(p.x), Double(p.y), Double(p.z)); counts[assign[i]] += 1 }
            for c in centers.indices where counts[c] > 0 { centers[c] = sums[c] / Double(counts[c]) }
        }
        var counts = [Int](repeating: 0, count: centers.count)
        for a in assign { counts[a] += 1 }
        let total = Double(px.count)
        return centers.indices
            .filter { counts[$0] > 0 }
            .map { Swatch(color: RGBA(centers[$0].x / 255, centers[$0].y / 255, centers[$0].z / 255), share: Double(counts[$0]) / total) }
            .sorted { $0.share != $1.share ? $0.share > $1.share : $0.color.hex < $1.color.hex }
    }
}

extension RGBA {
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    public var hsbComponentsPublic: (h: Double, s: Double, v: Double) { hsbComponents }
    var hsbComponents: (h: Double, s: Double, v: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
            h = (h / 6).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }
}

// MARK: - Photo theme

/// A Hue theme generated from a photo's palette. The file holds only the colors; the photo itself is included
/// only when the user opts in.
public struct PhotoTheme: Codable, Hashable, Sendable, Identifiable {
    public static let formatID = "hue-photo-theme"
    public static let maxPhotoBytes = 4 * 1024 * 1024

    public enum Variant: String, Codable, CaseIterable, Sendable, Identifiable {
        case tint, clearTinted = "clear-tinted", duotone, glass
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .tint: String(localized: "Tint")
            case .clearTinted: String(localized: "Clear Tinted")
            case .duotone: String(localized: "Duotone")
            case .glass: String(localized: "Photo glass")
            }
        }
    }

    public var format: String
    public var version: Int
    public var id: String
    public var name: String
    /// 3–5 colors, most common first ("#rrggbb").
    public var palette: [String]
    public var accent: String
    public var tint: String
    public var glassTint: String
    /// Top to bottom.
    public var gradient: [String]
    /// The photo as base64 PNG/JPEG, only when the user chose to include it in an exported file.
    public var photo: String?
    /// Local only: the stored copy of the photo in `CustomImageStore` (for Photo glass). Never exported.
    public var photoFile: String?

    public init(id: String, name: String, palette: [String], accent: String, tint: String, glassTint: String,
                gradient: [String], photo: String? = nil, photoFile: String? = nil) {
        format = Self.formatID; version = 1
        self.id = id; self.name = name; self.palette = palette; self.accent = accent; self.tint = tint
        self.glassTint = glassTint; self.gradient = gradient; self.photo = photo; self.photoFile = photoFile
    }

    /// Builds a theme from a palette (most common color first).
    public static func make(name: String, palette colors: [RGBA], photoFile: String? = nil) -> PhotoTheme {
        let colors = colors.isEmpty ? [RGBA(hex: "#5b8def")] : colors
        // Accent: the most colorful swatch that isn't too dark, lifted so it reads on glass.
        let accentSource = colors.max { a, b in
            let ha = a.hsbComponents, hb = b.hsbComponents
            return ha.s * (0.35 + ha.v) < hb.s * (0.35 + hb.v)
        } ?? colors[0]
        let ah = accentSource.hsbComponents
        let accent = ah.s < 0.12 ? accentSource : RGBA.hsb(ah.h, max(0.45, min(ah.s, 0.85)), max(ah.v, 0.78))
        let tintSource = colors.first { $0.hsbComponents.s > 0.15 } ?? colors[0]
        let th = tintSource.hsbComponents
        let tint = RGBA.hsb(th.h, min(max(th.s, 0.3), 0.7), min(max(th.v, 0.55), 0.85))
        let lightest = colors.max { $0.luminance < $1.luminance } ?? colors[0]
        let darkest = colors.min { $0.luminance < $1.luminance } ?? colors[0]
        let glassTint = lightest.mixed(with: .white, 0.45)
        let top = accent.mixed(with: lightest, 0.35), bottom = darkest.mixed(with: .black, 0.25)
        let hex = colors.map(\.hex)
        return PhotoTheme(id: slug(name, hex), name: name, palette: hex, accent: accent.hex, tint: tint.hex,
                          glassTint: glassTint.hex, gradient: [top.hex, bottom.hex], photoFile: photoFile)
    }

    static func slug(_ name: String, _ palette: [String]) -> String {
        let base = name.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" }
        let s = String(base).split(separator: "-").joined(separator: "-").prefix(24)
        let h = SHA256.hash(data: Data((name + palette.joined()).utf8)).prefix(3).map { String(format: "%02x", $0) }.joined()
        return (s.isEmpty ? "photo" : String(s)) + "-" + h
    }

    public var colors: [RGBA] { palette.map(RGBA.init(hex:)) }
    public var accentColor: RGBA { RGBA(hex: accent) }
    public var tintColor: RGBA { RGBA(hex: tint) }
    public var glassTintColor: RGBA { RGBA(hex: glassTint) }
    public var gradientColors: [RGBA] { gradient.map(RGBA.init(hex:)) }
    public var darkest: RGBA { colors.min { $0.luminance < $1.luminance } ?? .black }
    public var lightest: RGBA { colors.max { $0.luminance < $1.luminance } ?? .white }
    /// True when the picture is mostly dark (widgets then use the darker glass).
    public var isDark: Bool { (colors.first?.luminance ?? 0.5) < 0.32 }

    /// Icon settings for one variant.
    public func settings(_ variant: Variant) -> IconSettings {
        switch variant {
        case .tint: IconSettings(style: .tint, primary: accentColor)
        case .clearTinted: IconSettings(style: .tinted, primary: accentColor)
        case .duotone: IconSettings(style: .duotone, primary: darkest.mixed(with: .black, 0.35), secondary: lightest.mixed(with: .white, 0.4))
        case .glass:
            photoFile != nil
                ? IconSettings(style: .clear, primary: .white, material: .photo, materialPhoto: photoFile)
                : IconSettings(style: .tinted, primary: glassTintColor)
        }
    }

    public func themeID(_ variant: Variant) -> String { "photo:\(id):\(variant.rawValue)" }

    public func theme(_ variant: Variant) -> Theme {
        let s = settings(variant)
        return Theme(id: themeID(variant), name: "\(name) · \(variant.label)") { _ in s }
    }

    /// Parses "photo:<id>:<variant>".
    public static func parseThemeID(_ themeID: String) -> (id: String, variant: Variant)? {
        let parts = themeID.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "photo", let v = Variant(rawValue: String(parts[2])) else { return nil }
        return (String(parts[1]), v)
    }

    public enum FileError: LocalizedError {
        case notATheme, tooLarge
        public var errorDescription: String? {
            switch self {
            case .notATheme: String(localized: "This file is not a Hue photo theme.")
            case .tooLarge: String(localized: "The photo in this theme file is too large.")
            }
        }
    }

    /// The file to share: palette only, plus the photo when `includePhoto` is on.
    public func exported(includePhoto: Bool, images: CustomImageStore = .shared) throws -> Data {
        var copy = self
        copy.photoFile = nil
        copy.photo = includePhoto ? photoFile.flatMap { images.pngData(named: $0) }?.base64EncodedString() : nil
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(copy)
    }

    public static func decode(_ data: Data) throws -> PhotoTheme {
        guard data.count <= maxPhotoBytes * 2, var t = try? JSONDecoder().decode(PhotoTheme.self, from: data),
              t.format == formatID, t.version == 1, (1...8).contains(t.palette.count) else { throw FileError.notATheme }
        let hex = #"^#[0-9A-Fa-f]{6}$"#
        guard (t.palette + [t.accent, t.tint, t.glassTint] + t.gradient).allSatisfy({ RecipeValidator.matches($0, hex) }),
              t.name.count <= 80, RecipeValidator.matches(t.id, #"^[a-z0-9-]{1,40}$"#) else { throw FileError.notATheme }
        if let p = t.photo, p.count > maxPhotoBytes * 4 / 3 + 4 { throw FileError.tooLarge }
        t.photoFile = nil
        return t
    }
}

/// Saved photo themes in `~/Library/Application Support/Hue/photo-themes`.
public final class PhotoThemeStore: @unchecked Sendable {
    public static let shared = PhotoThemeStore()
    public let directory: URL
    private let lock = NSLock()
    private var themes: [String: PhotoTheme] = [:]

    public init(directory: URL = IconStore.defaultDirectory.appendingPathComponent("photo-themes", isDirectory: true)) {
        self.directory = directory
        reload()
    }

    public func reload() {
        var found: [String: PhotoTheme] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f), let t = try? JSONDecoder().decode(PhotoTheme.self, from: data),
                  t.format == PhotoTheme.formatID else { continue }
            found[t.id] = t
        }
        lock.lock(); themes = found; lock.unlock()
    }

    public var all: [PhotoTheme] {
        lock.lock(); defer { lock.unlock() }
        return themes.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func theme(id: String) -> PhotoTheme? {
        lock.lock(); defer { lock.unlock() }
        return themes[id]
    }

    public func save(_ theme: PhotoTheme) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var t = theme; t.photo = nil  // The local copy lives in custom-images (photoFile).
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Theme IDs are validated slugs, so they are safe file names.
        try enc.encode(t).write(to: directory.appendingPathComponent(t.id + ".json"), options: .atomic)
        lock.lock(); themes[t.id] = t; lock.unlock()
    }

    public func remove(_ id: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(id + ".json"))
        lock.lock(); themes[id] = nil; lock.unlock()
    }

    /// Imports a shared theme file, storing an included photo as a local copy.
    @discardableResult
    public func importFile(_ data: Data, images: CustomImageStore = .shared) throws -> PhotoTheme {
        var t = try PhotoTheme.decode(data)
        if let b64 = t.photo, let d = Data(base64Encoded: b64), let src = CGImageSourceCreateWithData(d as CFData, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            t.photoFile = try? images.store(img, maxPixels: Mosaic.maxPhotoPixels)
        }
        t.photo = nil
        try save(t)
        return t
    }
}
