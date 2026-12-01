import Foundation
import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import HueCore

/// A widget's summary when it is redacted on the lock screen: a title, a symbol and a non-identifying line.
public struct RedactedSummary: Codable, Hashable, Sendable {
    public var title: String
    public var symbol: String
    public var text: String
    public init(title: String, symbol: String, text: String) { self.title = title; self.symbol = symbol; self.text = text }
}

/// One widget in the screen saver's layout file.
public struct SaverItem: Codable, Hashable, Sendable {
    public var instance: WidgetInstance
    public var visibility: LockVisibility
    /// The cached value as JSON (the module's `Codable` value), for `.show` only.
    public var value: Data?
    /// For `.redacted` only.
    public var redacted: RedactedSummary?

    public init(instance: WidgetInstance, visibility: LockVisibility, value: Data? = nil, redacted: RedactedSummary? = nil) {
        self.instance = instance; self.visibility = visibility; self.value = value; self.redacted = redacted
    }
}

/// Everything the screen saver needs, written by Hue as `layout.json` (plus pictures) into a folder the saver
/// can read. The saver has no network access or credentials of its own: weather, GitHub and other data are the
/// values Hue last fetched.
public struct SaverLayout: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public var version = SaverLayout.currentVersion
    public var exportedAt: Date
    public var themeID: String
    public var settings: SaverSettings
    public var items: [SaverItem]
    /// Custom JSON sources used by shown command widgets, with the command and URL removed.
    public var commands: [CommandWidgetSpec]
    /// File name of the backdrop picture in the same folder, if any.
    public var backdrop: String?

    public init(exportedAt: Date = Date(), themeID: String, settings: SaverSettings, items: [SaverItem],
                commands: [CommandWidgetSpec] = [], backdrop: String? = nil) {
        self.exportedAt = exportedAt; self.themeID = themeID; self.settings = settings; self.items = items
        self.commands = commands; self.backdrop = backdrop
    }

    /// Widgets the saver updates itself because their data is local and harmless (time, CPU/memory).
    public static let liveKinds: Set<String> = ["clock", "system"]

    /// Picture file names (in the custom-images folder) the shown widgets use.
    public var imageNames: Set<String> {
        var out = Set<String>()
        for item in items where item.visibility == .show {
            if let b = item.instance.background { out.insert(b) }
            if item.instance.kind == "photo", let i = item.instance.options["image"], !i.isEmpty { out.insert(i) }
        }
        return out
    }
}

/// Builds and reads the saver's files. `makeLayout` is pure so the privacy filtering can be tested.
public enum SaverExport {
    public static let layoutFile = "layout.json"
    public static let backdropFile = "backdrop.jpg"
    public static let imagesFolder = "custom-images"

    /// `~/Library/Application Support/Hue/LockScreen` (or under `HUE_SUPPORT_DIR`).
    public static var defaultDirectory: URL { IconStore.defaultDirectory.appendingPathComponent("LockScreen", isDirectory: true) }

    /// The folder as seen from inside the screen saver. `legacyScreenSaver` is sandboxed, so `NSHomeDirectory()`
    /// points into its container; its sandbox allows reading the real home's Application Support, though.
    public static var directoryForSaver: URL {
        if let d = ProcessInfo.processInfo.environment["HUE_SAVER_DIR"], !d.isEmpty { return URL(fileURLWithPath: d, isDirectory: true) }
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Hue/LockScreen", isDirectory: true)
    }

    /// Applies each widget's lock screen setting. Hidden widgets are dropped; redacted ones keep only their size,
    /// position and a summary (their options and values are not written at all).
    public static func makeLayout(board: WidgetBoard, registry: WidgetRegistry, values: [UUID: any Sendable],
                                  themeID: String, now: Date = Date()) -> SaverLayout {
        let source = board.saver.source == .desktop ? board.widgets : preset(board.saver.source, from: board.widgets, registry: registry)
        var items: [SaverItem] = []
        var usedSpecs = Set<String>()
        for inst in source {
            // Launchers are for clicking: nothing to show on a locked screen.
            guard let module = registry.widget(inst.kind), !module.interactive else { continue }
            switch LockPrivacy.visibility(of: inst) {
            case .hidden:
                continue
            case .redacted:
                var bare = WidgetInstance(id: inst.id, kind: inst.kind, size: inst.size, placements: inst.placements, display: inst.display)
                bare.themeOverride = inst.themeOverride
                LockPrivacy.set(.redacted, on: &bare)
                items.append(SaverItem(instance: bare, visibility: .redacted,
                                       redacted: summary(for: inst, module: module, value: values[inst.id], now: now)))
            case .show:
                var copy = inst
                copy.options = copy.options.filter { k, _ in module.fields.first { $0.key == k }?.kind != .secret }
                let data = values[inst.id].flatMap { module.encodeValue($0) }
                if inst.kind == "command", let s = inst.options["spec"] { usedSpecs.insert(s) }
                items.append(SaverItem(instance: copy, visibility: .show, value: data))
            }
        }
        let specs = board.commands.filter { usedSpecs.contains($0.id) }.map { s -> CommandWidgetSpec in
            var c = s; c.command = nil; c.url = nil; c.approved = nil; return c
        }
        return SaverLayout(exportedAt: now, themeID: themeID, settings: board.saver, items: items, commands: specs)
    }

    /// Redacted text: a count for the calendar, nothing for everything else.
    static func summary(for inst: WidgetInstance, module: AnyHueWidget, value: (any Sendable)?, now: Date) -> RedactedSummary {
        if inst.kind == "calendar" {
            let cal = Calendar.current
            let n = (value as? [CalendarEvent])?.filter { cal.isDate($0.start, inSameDayAs: now) }.count
            let text = n.map { $0 == 0 ? L("No events today") : L("\($0) events today") } ?? L("Calendar")
            return RedactedSummary(title: module.name, symbol: module.symbol, text: text)
        }
        return RedactedSummary(title: module.name, symbol: module.symbol, text: L("Hidden while locked"))
    }

    /// Preset layouts. They reuse the user's own weather widget (city, units) when there is one.
    static func preset(_ source: SaverSettings.Source, from widgets: [WidgetInstance], registry: WidgetRegistry) -> [WidgetInstance] {
        func make(_ kind: String, _ size: WidgetSize, _ opts: [String: String] = [:]) -> WidgetInstance? {
            guard var i = registry.makeInstance(kind) else { return nil }
            i.size = size
            i.options.merge(opts) { $1 }
            LockPrivacy.set(.show, on: &i)
            return i
        }
        switch source {
        case .desktop:
            return widgets
        case .clock:
            return [make("clock", .large, ["face": "analog"])].compactMap { $0 }
        case .clockWeather:
            var weather = widgets.first { $0.kind == "weather" }
            weather?.size = .small
            if weather != nil, LockPrivacy.visibility(of: weather!) == .hidden { weather = nil }
            return [make("clock", .medium), weather, make("system", .small)].compactMap { $0 }
        }
    }

    // MARK: Files

    /// Replaces the folder's contents with the layout, the pictures it uses and the backdrop. Old files are
    /// removed first so data of a widget that is now hidden doesn't linger.
    public static func write(_ layout: SaverLayout, backdrop: CGImage?, images: CustomImageStore = .shared, to dir: URL = defaultDirectory) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir.appendingPathComponent(imagesFolder), withIntermediateDirectories: true)
        var layout = layout
        if let backdrop, writeJPEG(backdrop, to: dir.appendingPathComponent(backdropFile)) { layout.backdrop = backdropFile }
        for name in layout.imageNames {
            let src = images.url(for: name)
            try? fm.copyItem(at: src, to: dir.appendingPathComponent(imagesFolder).appendingPathComponent(src.lastPathComponent))
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(layout).write(to: dir.appendingPathComponent(layoutFile), options: .atomic)
    }

    public static func read(from dir: URL = directoryForSaver) -> SaverLayout? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(layoutFile)) else { return nil }
        return try? JSONDecoder().decode(SaverLayout.self, from: data)
    }

    public static func readBackdrop(_ layout: SaverLayout, from dir: URL = directoryForSaver) -> CGImage? {
        guard let name = layout.backdrop,
              let src = CGImageSourceCreateWithURL(dir.appendingPathComponent((name as NSString).lastPathComponent) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    /// A blurred, downscaled copy of the main display's wallpaper, or nil when it can't be read (e.g. a
    /// dynamic/aerial wallpaper that isn't a still image).
    @MainActor public static func blurredWallpaper(maxPixels: Int = 1600) -> CGImage? {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let input = CIImage(cgImage: thumb)
        let out = input.clampedToExtent().applyingGaussianBlur(sigma: Double(maxPixels) / 60)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.15, kCIInputBrightnessKey: -0.04])
            .cropped(to: input.extent)
        return WidgetComposer.ci.createCGImage(out, from: input.extent)
    }
}
