import Foundation
import CryptoKit

// MARK: - Glyph tuning

/// How the glyph of one icon is separated for the glass styles. Every field is optional; missing fields use
/// Hue's automatic defaults. Stored in `IconSettings.tuning` and in recipes (`glyph`).
public struct GlyphTuning: Codable, Hashable, Sendable {
    /// Where the glyph comes from.
    public enum Source: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Hue's automatic separation (color separation, then Vision, then brightness).
        case auto
        /// Pixels close to `color` (or, with `invert`, everything that is not that color).
        case color
        /// The icon's brightest structure (or, with `invert`, its darkest).
        case luminance
        /// The icon's own transparency (for icons that are already a shape without a plate).
        case alpha
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .auto: L("Automatic")
            case .color: L("By color")
            case .luminance: L("Brightest parts")
            case .alpha: L("Icon shape")
            }
        }
    }

    /// A rectangle in unit coordinates of the 1024 icon canvas (top-left origin).
    public struct Region: Codable, Hashable, Sendable {
        public var x: Double, y: Double, width: Double, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
        public static let whole = Region(x: 0, y: 0, width: 1, height: 1)
    }

    public var source: Source?
    /// Color distance (0...1) from the background above which a pixel is solid glyph. Default 0.28.
    public var threshold: Double?
    /// Border of the icon body that is ignored, as a fraction of the body (0...0.3). Default ≈ 0.022.
    public var inset: Double?
    /// Extra room around the glyph on the new plate (0...0.5). Default 0.
    public var padding: Double?
    /// "#rrggbb": the glyph color for `source: color`.
    public var color: String?
    /// How far a pixel may be from `color` and still count (0.02...0.8). Default 0.18.
    public var tolerance: Double?
    /// Only this part of the icon can be glyph.
    public var region: Region?
    /// Swap glyph and background (for dark marks on a light plate, or "everything except this color").
    public var invert: Bool?

    public init(source: Source? = nil, threshold: Double? = nil, inset: Double? = nil, padding: Double? = nil,
                color: String? = nil, tolerance: Double? = nil, region: Region? = nil, invert: Bool? = nil) {
        self.source = source; self.threshold = threshold; self.inset = inset; self.padding = padding
        self.color = color; self.tolerance = tolerance; self.region = region; self.invert = invert
    }

    public static let defaultThreshold = 0.28
    public static let defaultInset = 18.0 / 824
    public static let defaultTolerance = 0.18

    public var effectiveSource: Source { source ?? .auto }
    public var effectiveThreshold: Double { min(max(threshold ?? Self.defaultThreshold, 0.05), 0.9) }
    public var effectiveInset: Double { min(max(inset ?? Self.defaultInset, 0), 0.3) }
    public var effectivePadding: Double { min(max(padding ?? 0, 0), 0.5) }
    public var effectiveTolerance: Double { min(max(tolerance ?? Self.defaultTolerance, 0.02), 0.8) }
    public var isInverted: Bool { invert ?? false }

    /// True when nothing differs from the automatic defaults.
    public var isDefault: Bool { self == GlyphTuning() }

    /// Field-wise override: values set in `other` win.
    public func merged(with other: GlyphTuning?) -> GlyphTuning {
        guard let o = other else { return self }
        return GlyphTuning(source: o.source ?? source, threshold: o.threshold ?? threshold, inset: o.inset ?? inset,
                           padding: o.padding ?? padding, color: o.color ?? color, tolerance: o.tolerance ?? tolerance,
                           region: o.region ?? region, invert: o.invert ?? invert)
    }
}

// MARK: - Glass materials

/// The surface of the glass plate for Clear, Clear Dark and Tinted. Every material keeps the plate
/// translucent, so the desktop still shows through.
public enum GlassMaterial: String, Codable, CaseIterable, Sendable, Identifiable {
    case frosted, fluted, prism, dew, photo
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .frosted: L("Frosted")
        case .fluted: L("Fluted")
        case .prism: L("Prism")
        case .dew: L("Dew")
        case .photo: L("Photo glass")
        }
    }
    public var summary: String {
        switch self {
        case .frosted: L("Smooth frosted glass (the classic Clear look).")
        case .fluted: L("Vertical reeded glass: ribs bend the glyph into stripes.")
        case .prism: L("Rainbow dispersion along the edges.")
        case .dew: L("Water droplets on the glass.")
        case .photo: L("A photo of yours behind frosted glass.")
        }
    }
    /// The name of the "Make everything glass" theme. Spelled out per material because the labels already read
    /// as glass in some languages ("Photo glass", "すりガラス"), so "\(label) glass" would say glass twice.
    public var glassName: String {
        switch self {
        case .frosted: L("Frosted glass")
        case .fluted: L("Fluted glass")
        case .prism: L("Prism glass")
        case .dew: L("Dew glass")
        case .photo: L("Photo glass")
        }
    }
    /// Styles that can use a material.
    public static func supports(_ style: IconStyle) -> Bool { [.clear, .clearDark, .tinted].contains(style) }
}

// MARK: - Recipe

/// Per-app tuning shared as data: how to separate the glyph, which style looks best, small per-style tweaks.
/// A recipe never contains images or code. See docs/recipes.md and docs/recipes.schema.json.
public struct Recipe: Codable, Hashable, Sendable, Identifiable {
    public static let schemaVersion = 1
    public static let maxBytes = 32 * 1024

    public struct Recommended: Codable, Hashable, Sendable {
        public var style: IconStyle?
        public var theme: String?
        public var material: GlassMaterial?
        public init(style: IconStyle? = nil, theme: String? = nil, material: GlassMaterial? = nil) {
            self.style = style; self.theme = theme; self.material = material
        }
    }

    public struct StyleTweak: Codable, Hashable, Sendable {
        public var glyph: GlyphTuning?
        /// "#rrggbb": replaces the style's color (Tint, Tinted, Clear Dark glyph, Metal plate tint).
        public var color: String?
        public var material: GlassMaterial?
        public init(glyph: GlyphTuning? = nil, color: String? = nil, material: GlassMaterial? = nil) {
            self.glyph = glyph; self.color = color; self.material = material
        }
    }

    public var schema: Int
    public var bundleID: String
    public var name: String?
    public var author: String?
    public var notes: String?
    public var minHueVersion: String?
    /// Increases with every change in the catalog, so Hue can offer updates.
    public var revision: Int?
    public var glyph: GlyphTuning?
    public var recommended: Recommended?
    /// Keyed by style id ("clear", "clear-dark", "tinted", …).
    public var styles: [String: StyleTweak]?

    public var id: String { bundleID }

    public init(bundleID: String, name: String? = nil, author: String? = nil, notes: String? = nil,
                minHueVersion: String? = HueInfo.version, revision: Int? = 1, glyph: GlyphTuning? = nil,
                recommended: Recommended? = nil, styles: [String: StyleTweak]? = nil) {
        schema = Self.schemaVersion
        self.bundleID = bundleID; self.name = name; self.author = author; self.notes = notes
        self.minHueVersion = minHueVersion; self.revision = revision; self.glyph = glyph
        self.recommended = recommended; self.styles = styles
    }

    /// The glyph tuning for `style`: the base `glyph` with the style's own `glyph` on top.
    public func tuning(for style: IconStyle) -> GlyphTuning {
        (glyph ?? GlyphTuning()).merged(with: styles?[style.rawValue]?.glyph)
    }

    public func tweak(for style: IconStyle) -> StyleTweak? { styles?[style.rawValue] }

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(self)
    }

    /// Validates `data` against the recipe schema, then decodes it. Throws `RecipeValidator.Failure`.
    public static func decode(_ data: Data) throws -> Recipe {
        try RecipeValidator.validate(data)
        do { return try JSONDecoder().decode(Recipe.self, from: data) } catch {
            throw RecipeValidator.Failure(["not a valid recipe: \(error.localizedDescription)"])
        }
    }
}

// MARK: - Version helpers

public enum HueVersion {
    /// Compares dotted versions numerically ("1.10.0" > "1.9.2").
    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    public static func supports(_ minimum: String?, current: String = HueInfo.version) -> Bool {
        guard let minimum else { return true }
        return compare(minimum, current) != .orderedDescending
    }
}

// MARK: - Validation

/// Checks recipe JSON against the rules of docs/recipes.schema.json without any third-party library:
/// known keys only, types, ranges, patterns and a size limit. Recipes are data; nothing in them is executed.
public enum RecipeValidator {
    public struct Failure: LocalizedError, Equatable {
        public var problems: [String]
        public init(_ problems: [String]) { self.problems = problems }
        public var errorDescription: String? {
            L("This recipe isn't valid: ") + problems.prefix(4).joined(separator: "; ")
        }
    }

    // Keep these in sync with docs/recipes.schema.json (a unit test compares them).
    public static let topKeys: Set<String> = ["$schema", "schema", "bundleID", "name", "author", "notes", "minHueVersion",
                                              "revision", "glyph", "recommended", "styles"]
    public static let glyphKeys: Set<String> = ["source", "threshold", "inset", "padding", "color", "tolerance", "region", "invert"]
    public static let regionKeys: Set<String> = ["x", "y", "width", "height"]
    public static let recommendedKeys: Set<String> = ["style", "theme", "material"]
    public static let tweakKeys: Set<String> = ["glyph", "color", "material"]
    public static let ranges: [String: ClosedRange<Double>] = [
        "threshold": 0.05...0.9, "inset": 0...0.3, "padding": 0...0.5, "tolerance": 0.02...0.8,
    ]

    static let bundleIDPattern = #"^[A-Za-z0-9-]+(\.[A-Za-z0-9_-]+)+$"#
    static let hexPattern = #"^#[0-9A-Fa-f]{6}$"#
    static let versionPattern = #"^[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?$"#
    static let themePattern = #"^[a-z0-9:-]{1,64}$"#

    public static func validate(_ data: Data) throws {
        var problems: [String] = []
        guard data.count <= Recipe.maxBytes else {
            throw Failure(["file is larger than \(Recipe.maxBytes / 1024) KB"])
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data), let root = obj as? [String: Any] else {
            throw Failure(["not a JSON object"])
        }
        check(root, path: "", problems: &problems)
        if !problems.isEmpty { throw Failure(problems) }
    }

    static func check(_ root: [String: Any], path: String, problems p: inout [String]) {
        unknown(root, topKeys, "", &p)
        if let v = root["schema"] {
            if integer(v) != Recipe.schemaVersion { p.append("schema must be \(Recipe.schemaVersion)") }
        } else { p.append("schema is required") }
        if let v = root["bundleID"] {
            if let s = v as? String, s.count <= 155, matches(s, bundleIDPattern) {} else { p.append("bundleID must look like com.example.App") }
        } else { p.append("bundleID is required") }
        string(root["name"], "name", max: 80, &p)
        string(root["author"], "author", max: 80, &p)
        string(root["notes"], "notes", max: 1000, &p)
        if let v = root["minHueVersion"], !((v as? String).map { matches($0, versionPattern) } ?? false) {
            p.append("minHueVersion must look like 1.2.0")
        }
        if let v = root["revision"], !((integer(v)).map { (1...1_000_000).contains($0) } ?? false) {
            p.append("revision must be a whole number from 1")
        }
        if let v = root["glyph"] { glyph(v, "glyph", &p) }
        if let v = root["recommended"] {
            if let r = v as? [String: Any] {
                unknown(r, recommendedKeys, "recommended.", &p)
                if let s = r["style"], !((s as? String).map { IconStyle(rawValue: $0) != nil } ?? false) {
                    p.append("recommended.style is not a Hue style")
                }
                if let t = r["theme"], !((t as? String).map { matches($0, themePattern) } ?? false) {
                    p.append("recommended.theme must be a theme id")
                }
                material(r["material"], "recommended.material", &p)
            } else { p.append("recommended must be an object") }
        }
        if let v = root["styles"] {
            if let styles = v as? [String: Any] {
                for (key, value) in styles.sorted(by: { $0.key < $1.key }) {
                    if IconStyle(rawValue: key) == nil { p.append("styles.\(key) is not a Hue style"); continue }
                    guard let t = value as? [String: Any] else { p.append("styles.\(key) must be an object"); continue }
                    unknown(t, tweakKeys, "styles.\(key).", &p)
                    if let g = t["glyph"] { glyph(g, "styles.\(key).glyph", &p) }
                    hex(t["color"], "styles.\(key).color", &p)
                    material(t["material"], "styles.\(key).material", &p)
                }
            } else { p.append("styles must be an object") }
        }
    }

    static func glyph(_ v: Any, _ path: String, _ p: inout [String]) {
        guard let g = v as? [String: Any] else { p.append("\(path) must be an object"); return }
        unknown(g, glyphKeys, path + ".", &p)
        if let s = g["source"], !((s as? String).map { GlyphTuning.Source(rawValue: $0) != nil } ?? false) {
            p.append("\(path).source must be one of " + GlyphTuning.Source.allCases.map(\.rawValue).joined(separator: ", "))
        }
        for (key, range) in ranges.sorted(by: { $0.key < $1.key }) {
            guard let raw = g[key] else { continue }
            guard let n = number(raw), range.contains(n) else {
                p.append("\(path).\(key) must be a number from \(range.lowerBound) to \(range.upperBound)"); continue
            }
        }
        hex(g["color"], "\(path).color", &p)
        if let inv = g["invert"], !isBool(inv) { p.append("\(path).invert must be true or false") }
        if let r = g["region"] {
            guard let region = r as? [String: Any] else { p.append("\(path).region must be an object"); return }
            unknown(region, regionKeys, "\(path).region.", &p)
            var vals: [String: Double] = [:]
            for k in ["x", "y", "width", "height"] {
                guard let n = region[k].flatMap(number), (0...1).contains(n) else {
                    p.append("\(path).region.\(k) must be a number from 0 to 1"); continue
                }
                vals[k] = n
            }
            if let x = vals["x"], let w = vals["width"], x + w > 1.0001 { p.append("\(path).region is wider than the icon") }
            if let y = vals["y"], let h = vals["height"], y + h > 1.0001 { p.append("\(path).region is taller than the icon") }
            if let w = vals["width"], let h = vals["height"], w < 0.05 || h < 0.05 { p.append("\(path).region is too small") }
        }
    }

    static func unknown(_ obj: [String: Any], _ allowed: Set<String>, _ prefix: String, _ p: inout [String]) {
        for k in obj.keys.sorted() where !allowed.contains(k) { p.append("unknown key \(prefix)\(k)") }
    }

    static func string(_ v: Any?, _ name: String, max: Int, _ p: inout [String]) {
        guard let v else { return }
        guard let s = v as? String, s.count <= max else { p.append("\(name) must be text up to \(max) characters"); return }
        if s.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && $0 != "\n" }) {
            p.append("\(name) contains control characters")
        }
    }

    static func hex(_ v: Any?, _ name: String, _ p: inout [String]) {
        guard let v else { return }
        if !((v as? String).map { matches($0, hexPattern) } ?? false) { p.append("\(name) must look like #RRGGBB") }
    }

    static func material(_ v: Any?, _ name: String, _ p: inout [String]) {
        guard let v else { return }
        if !((v as? String).map { GlassMaterial(rawValue: $0) != nil } ?? false) {
            p.append("\(name) must be one of " + GlassMaterial.allCases.map(\.rawValue).joined(separator: ", "))
        }
    }

    static func isBool(_ v: Any) -> Bool {
        guard let n = v as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    static func number(_ v: Any) -> Double? {
        guard let n = v as? NSNumber, !isBool(n) else { return nil }
        let d = n.doubleValue
        return d.isFinite ? d : nil
    }

    static func integer(_ v: Any) -> Int? {
        guard let d = number(v), d == d.rounded(), abs(d) < 1e9 else { return nil }
        return Int(d)
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }
}

// MARK: - Local store

/// Installed recipes in `~/Library/Application Support/Hue/recipes` (one JSON file per bundle ID), the
/// cached catalog index, and the apps where the user turned recipes off.
public final class RecipeStore: @unchecked Sendable {
    public static let shared = RecipeStore()

    public let directory: URL
    private let lock = NSLock()
    private var recipes: [String: Recipe] = [:]
    private var disabled: Set<String> = []
    private var origins: [String: String] = [:]

    public var installedDir: URL { directory.appendingPathComponent("installed", isDirectory: true) }
    public var indexCacheURL: URL { directory.appendingPathComponent("index-cache.json") }
    var stateURL: URL { directory.appendingPathComponent("state.json") }

    public static let catalogURLKey = "recipeCatalogURL"
    public static let defaultCatalogURL = "https://raw.githubusercontent.com/hina-kura49/hue-recipes/main/index.json"

    public static var catalogURL: String {
        let s = UserDefaults.standard.string(forKey: catalogURLKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? defaultCatalogURL : s
    }

    public init(directory: URL = IconStore.defaultDirectory.appendingPathComponent("recipes", isDirectory: true)) {
        self.directory = directory
        reload()
    }

    private struct State: Codable { var disabled: [String]; var origins: [String: String] }

    public func reload() {
        var found: [String: Recipe] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: installedDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f), let r = try? Recipe.decode(data) else { continue }
            found[r.bundleID] = r
        }
        let state = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(State.self, from: $0) }
        lock.lock()
        recipes = found
        disabled = Set(state?.disabled ?? [])
        origins = state?.origins ?? [:]
        lock.unlock()
    }

    private func saveState() {
        lock.lock(); let s = State(disabled: disabled.sorted(), origins: origins); lock.unlock()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(s).write(to: stateURL, options: .atomic)
    }

    /// Every installed recipe, sorted by bundle ID.
    public var installed: [Recipe] {
        lock.lock(); defer { lock.unlock() }
        return recipes.values.sorted { $0.bundleID < $1.bundleID }
    }

    /// The installed recipe for an app, even when the user turned it off.
    public func installedRecipe(for bundleID: String?) -> Recipe? {
        guard let bundleID else { return nil }
        lock.lock(); defer { lock.unlock() }
        return recipes[bundleID]
    }

    /// The recipe Hue should apply: installed and not turned off.
    public func activeRecipe(for bundleID: String?) -> Recipe? {
        guard let bundleID else { return nil }
        lock.lock(); defer { lock.unlock() }
        return disabled.contains(bundleID) ? nil : recipes[bundleID]
    }

    /// "catalog", "file", "url" or "local" (made in the Tune panel).
    public func origin(of bundleID: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return origins[bundleID]
    }

    public func isDisabled(_ bundleID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return disabled.contains(bundleID)
    }

    public func setDisabled(_ bundleID: String, _ off: Bool) {
        lock.lock()
        if off { disabled.insert(bundleID) } else { disabled.remove(bundleID) }
        lock.unlock()
        saveState()
    }

    public enum InstallError: LocalizedError {
        case tooNew(String)
        public var errorDescription: String? {
            switch self {
            case .tooNew(let v): L("This recipe needs Hue \(v) or later.")
            }
        }
    }

    /// Validates and installs recipe JSON. Returns the recipe. Replaces an earlier recipe for the same app.
    @discardableResult
    public func install(_ data: Data, origin: String) throws -> Recipe {
        let recipe = try Recipe.decode(data)
        guard HueVersion.supports(recipe.minHueVersion) else { throw InstallError.tooNew(recipe.minHueVersion ?? "") }
        try FileManager.default.createDirectory(at: installedDir, withIntermediateDirectories: true)
        // Re-encode: the stored file contains only fields Hue understands.
        try recipe.encoded().write(to: fileURL(for: recipe.bundleID), options: .atomic)
        lock.lock(); recipes[recipe.bundleID] = recipe; origins[recipe.bundleID] = origin; lock.unlock()
        saveState()
        return recipe
    }

    public func remove(_ bundleID: String) {
        try? FileManager.default.removeItem(at: fileURL(for: bundleID))
        lock.lock(); recipes[bundleID] = nil; origins[bundleID] = nil; disabled.remove(bundleID); lock.unlock()
        saveState()
    }

    func fileURL(for bundleID: String) -> URL {
        // Bundle IDs are validated (letters, digits, dots, dashes, underscores), so they are safe file names.
        installedDir.appendingPathComponent(bundleID + ".json")
    }

    // MARK: Catalog cache

    public func cachedIndex() -> (index: RecipeIndex, date: Date)? {
        guard let data = try? Data(contentsOf: indexCacheURL), let idx = try? RecipeIndex.decode(data) else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: indexCacheURL.path)[.modificationDate] as? Date) ?? .distantPast
        return (idx, date)
    }

    public func cacheIndex(_ data: Data) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: indexCacheURL, options: .atomic)
    }
}

// MARK: - Catalog

/// The community catalog's `index.json`: one entry per recipe, with its path and checksum.
public struct RecipeIndex: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable, Identifiable {
        public var bundleID: String
        public var name: String
        public var author: String?
        public var notes: String?
        public var revision: Int
        /// Relative to the index ("recipes/com.example.app.json").
        public var path: String
        public var sha256: String
        public var bytes: Int
        public var minHueVersion: String?
        public var recommendedStyle: String?
        public var id: String { bundleID }
    }
    public static let formatID = "hue-recipe-index"
    public static let maxBytes = 1_000_000
    public static let maxEntries = 5000

    public var format: String
    public var version: Int
    public var generated: String?
    public var recipes: [Entry]

    public init(recipes: [Entry], generated: String? = nil) {
        format = Self.formatID; version = 1; self.generated = generated; self.recipes = recipes
    }

    public enum IndexError: LocalizedError {
        case invalid(String)
        public var errorDescription: String? {
            switch self { case .invalid(let why): L("The recipe catalog isn't valid: \(why)") }
        }
    }

    public static func decode(_ data: Data) throws -> RecipeIndex {
        guard data.count <= maxBytes else { throw IndexError.invalid(L("larger than 1 MB")) }
        guard let idx = try? JSONDecoder().decode(RecipeIndex.self, from: data), idx.format == formatID else {
            throw IndexError.invalid(L("not a Hue recipe index"))
        }
        guard idx.version == 1 else { throw IndexError.invalid(L("made for a newer Hue (version \(idx.version))")) }
        guard idx.recipes.count <= maxEntries else { throw IndexError.invalid(L("too many entries")) }
        // Drop entries that could point outside the catalog or are malformed, instead of failing the whole index.
        var clean = idx
        clean.recipes = idx.recipes.filter { e in
            RecipeValidator.matches(e.bundleID, RecipeValidator.bundleIDPattern) && RecipeCatalog.isSafeRelativePath(e.path)
                && e.sha256.count == 64 && e.bytes > 0 && e.bytes <= Recipe.maxBytes && e.name.count <= 80
        }
        return clean
    }
}

/// Fetches the catalog index and individual recipes. Only https (or local file) URLs, size limits, checksums.
public enum RecipeCatalog {
    public enum FetchError: LocalizedError {
        case badURL, tooLarge, checksum, http(Int)
        public var errorDescription: String? {
            switch self {
            case .badURL: L("Use an https:// address for the recipe catalog.")
            case .tooLarge: L("The download is larger than Hue allows for recipes.")
            case .checksum: L("The recipe doesn't match the catalog's checksum.")
            case .http(let code): L("The server answered with error \(code).")
            }
        }
    }

    public static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" || url.isFileURL
    }

    static func isSafeRelativePath(_ path: String) -> Bool {
        !path.isEmpty && path.count < 300 && !path.hasPrefix("/") && !path.contains("..") && !path.contains("\\")
            && !path.contains(":") && path.hasSuffix(".json")
    }

    /// Resolves an entry's path against the index URL (same host and folder only).
    public static func recipeURL(for entry: RecipeIndex.Entry, indexURL: URL) -> URL? {
        guard isSafeRelativePath(entry.path) else { return nil }
        return URL(string: entry.path, relativeTo: indexURL.deletingLastPathComponent())?.absoluteURL
    }

    static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.httpAdditionalHeaders = ["User-Agent": "Hue/\(HueInfo.version)"]
        return URLSession(configuration: cfg)
    }()

    /// Downloads `url` with a size limit.
    public static func download(_ url: URL, maxBytes: Int) async throws -> Data {
        guard isAllowed(url) else { throw FetchError.badURL }
        if url.isFileURL {
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            guard size <= maxBytes else { throw FetchError.tooLarge }
            return try Data(contentsOf: url)
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { throw FetchError.http(http.statusCode) }
        guard data.count <= maxBytes else { throw FetchError.tooLarge }
        return data
    }

    public static func fetchIndex(_ url: URL) async throws -> (RecipeIndex, Data) {
        let data = try await download(url, maxBytes: RecipeIndex.maxBytes)
        return (try RecipeIndex.decode(data), data)
    }

    /// Downloads a recipe listed in the index and checks size and SHA-256 before returning it.
    public static func fetchRecipe(_ entry: RecipeIndex.Entry, indexURL: URL) async throws -> Data {
        guard let url = recipeURL(for: entry, indexURL: indexURL) else { throw FetchError.badURL }
        let data = try await download(url, maxBytes: Recipe.maxBytes)
        guard sha256(data) == entry.sha256.lowercased() else { throw FetchError.checksum }
        return data
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// What the catalog means for the user's apps.
    public enum Status: Equatable, Sendable { case available, installed, updateAvailable, notInstalledApp }

    public static func status(of entry: RecipeIndex.Entry, store: RecipeStore, installedBundleIDs: Set<String>) -> Status {
        if let r = store.installedRecipe(for: entry.bundleID) {
            return (r.revision ?? 0) < entry.revision && store.origin(of: entry.bundleID) == "catalog" ? .updateAvailable : .installed
        }
        return installedBundleIDs.contains(entry.bundleID) ? .available : .notInstalledApp
    }
}
