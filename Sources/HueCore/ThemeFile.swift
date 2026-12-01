import Foundation
import ImageIO

/// A shareable JSON file of per-app styles.
///
///     { "format": "hue-theme", "version": 1, "name": "My desk",
///       "apps": [ { "bundleID": "com.tinyspeck.slackmacgap", "name": "Slack",
///                   "settings": { "style": "glass", "primary": {...}, "secondary": {...} } } ] }
///
/// On import, apps are matched by bundle ID first, then by display name.
public struct ThemeFile: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var bundleID: String?
        public var name: String
        public var settings: IconSettings
        /// Base64 PNG of an imported image (`settings.custom`). Only images the user imported are included;
        /// app icons themselves are never written to a theme file.
        public var customImage: String?
        public init(bundleID: String?, name: String, settings: IconSettings, customImage: String? = nil) {
            self.bundleID = bundleID; self.name = name; self.settings = settings; self.customImage = customImage
        }
    }

    public static let formatID = "hue-theme"
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var name: String
    public var apps: [Entry]

    public init(name: String, apps: [Entry]) {
        format = Self.formatID; version = Self.currentVersion; self.name = name; self.apps = apps
    }

    public enum ThemeError: LocalizedError {
        case notATheme, unsupportedVersion(Int)
        public var errorDescription: String? {
            switch self {
            case .notATheme: L("This file is not a Hue theme.")
            case .unsupportedVersion(let v): L("This theme was made by a newer Hue (format \(v)).")
            }
        }
    }

    /// Builds a theme from the current per-app settings, skipping apps left at Original.
    public static func make(name: String, apps: [AppEntry], settings: [String: IconSettings],
                            images: CustomImageStore = .shared) -> ThemeFile {
        let entries = apps.compactMap { app -> Entry? in
            guard let s = settings[app.path], s.style != .original || s.custom != nil else { return nil }
            let data = s.custom.flatMap { images.pngData(named: $0.file) }?.base64EncodedString()
            var settings = s
            if s.custom != nil && data == nil { settings.custom = nil }  // The image file is gone: drop the reference.
            return Entry(bundleID: app.bundleID, name: app.name, settings: settings, customImage: data)
        }
        return ThemeFile(name: name, apps: entries)
    }

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    public static func decode(_ data: Data) throws -> ThemeFile {
        guard let t = try? JSONDecoder().decode(ThemeFile.self, from: data), t.format == formatID else {
            throw ThemeError.notATheme
        }
        guard t.version <= currentVersion else { throw ThemeError.unsupportedVersion(t.version) }
        return t
    }

    /// Stores embedded images in `images` and points the settings at the stored copies.
    public mutating func importImages(into images: CustomImageStore = .shared) {
        for i in apps.indices {
            guard apps[i].settings.custom != nil else { continue }
            guard let b64 = apps[i].customImage, let data = Data(base64Encoded: b64),
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let name = try? images.store(img) else { apps[i].settings.custom = nil; continue }
            apps[i].settings.custom?.file = name
        }
    }

    /// Resolves entries against installed apps. Returns settings keyed by app path, and entries with no match.
    public func match(_ installed: [AppEntry]) -> (settings: [String: IconSettings], missing: [Entry]) {
        var byID: [String: AppEntry] = [:]
        var byName: [String: AppEntry] = [:]
        for a in installed {
            if let id = a.bundleID, byID[id] == nil { byID[id] = a }
            let key = a.name.lowercased()
            if byName[key] == nil { byName[key] = a }
        }
        var out: [String: IconSettings] = [:]
        var missing: [Entry] = []
        for e in apps {
            if let id = e.bundleID, let a = byID[id] { out[a.path] = e.settings }
            else if let a = byName[e.name.lowercased()] { out[a.path] = e.settings }
            else { missing.append(e) }
        }
        return (out, missing)
    }
}
