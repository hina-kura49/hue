import Foundation
import CoreGraphics

// Single desktop icons: one app, file or folder per desktop item, placed anywhere like the icons Finder puts on
// the desktop. Saved in widgets.json as widgets of kind "app-icon" whose window is exactly as big as the icon and
// its name. (The kind and the "app" option keep their names so existing layouts still load.)

/// The options of one app icon widget (`WidgetInstance.options`).
public struct AppIconOptions: Equatable, Sendable {
    public static let appKey = "app"
    public static let iconSizeKey = "iconSize"
    public static let labelKey = "label"
    /// The launcher set the icon was split from ("Place Apps Separately"), so it can be grouped again.
    public static let setKey = "set"

    public static let defaultIconSize: Double = 64
    public static let iconSizeRange = 32.0...128.0

    /// The app bundle, file or folder the icon opens (absolute path; any kind since files and folders were added).
    public var app: String
    /// Icon edge in points.
    public var iconSize: Double
    /// The app's name under the icon.
    public var label: Bool
    public var set: UUID?

    public init(app: String, iconSize: Double = AppIconOptions.defaultIconSize, label: Bool = true, set: UUID? = nil) {
        self.app = app
        self.iconSize = min(max(iconSize, Self.iconSizeRange.lowerBound), Self.iconSizeRange.upperBound)
        self.label = label
        self.set = set
    }

    /// Reads hand-edited values leniently: a missing or unreadable size is the default, out-of-range sizes are
    /// clamped, and the label is on unless it is "false", "0", "no" or "off".
    public init(_ options: [String: String]) {
        let size = options[Self.iconSizeKey].flatMap(Double.init) ?? Self.defaultIconSize
        let label = options[Self.labelKey].map { !["false", "0", "no", "off"].contains($0.lowercased()) } ?? true
        self.init(app: options[Self.appKey] ?? "", iconSize: size.isFinite ? size : Self.defaultIconSize, label: label,
                  set: options[Self.setKey].flatMap(UUID.init(uuidString:)))
    }

    public var dictionary: [String: String] {
        var d = [Self.appKey: app, Self.iconSizeKey: String(format: "%g", iconSize), Self.labelKey: label ? "true" : "false"]
        if let set { d[Self.setKey] = set.uuidString }
        return d
    }
}

/// What an app icon widget points at, so it can open the right way and show a placeholder when the item is gone.
public enum DesktopItem {
    public enum Kind: Equatable, Sendable {
        /// No path set yet.
        case none
        case app
        case folder
        case file
        /// The path doesn't exist any more (moved, renamed or deleted).
        case missing
    }

    /// The kind of item at `path`. App bundles are folders ending in ".app".
    public static func kind(of path: String, fileManager: FileManager = .default) -> Kind {
        guard !path.isEmpty else { return .none }
        var dir: ObjCBool = false
        guard path.hasPrefix("/"), fileManager.fileExists(atPath: path, isDirectory: &dir) else { return .missing }
        if dir.boolValue { return path.hasSuffix(".app") ? .app : .folder }
        return .file
    }

    /// True for anything that can go on the desktop as an app icon widget: an existing app, file or folder.
    /// (Launcher sets stay apps only; they use `LauncherApps.isApp`.)
    public static func isPlaceable(_ path: String, fileManager: FileManager = .default) -> Bool {
        switch kind(of: path, fileManager: fileManager) {
        case .app, .folder, .file: true
        case .none, .missing: false
        }
    }

    /// The dropped or chosen paths that can be placed, standardized, in order and without duplicates.
    public static func placeable(_ paths: [String], fileManager: FileManager = .default) -> [String] {
        var seen = Set<String>()
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            .filter { isPlaceable($0, fileManager: fileManager) && seen.insert($0).inserted }
    }

    /// The name under the icon: Finder's display name (without ".app"), or the last path component when the
    /// item is gone.
    public static func name(_ path: String, fileManager: FileManager = .default) -> String {
        guard kind(of: path, fileManager: fileManager) != .missing else {
            let last = (path as NSString).lastPathComponent
            return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
        }
        return LauncherApps.name(path)
    }
}

/// Where the icon and the name go inside an app icon widget, in points from its top-left corner.
public struct AppIconGeometry: Equatable, Sendable {
    public let size: CGSize
    public let icon: CGRect
    public let label: CGRect?
    public let labelFontSize: CGFloat

    public init(iconSize: Double, label: Bool) {
        let s = CGFloat(iconSize)
        let pad: CGFloat = 6
        labelFontSize = (min(13, max(11, s * 0.2)) * 2).rounded() / 2
        let lineHeight = (labelFontSize * 1.3).rounded(.up)
        // Room beside the icon so names a bit wider than it still fit, like Finder's desktop labels.
        let width = (s + max(28, s * 0.5)).rounded()
        icon = CGRect(x: (width - s) / 2, y: pad, width: s, height: s)
        self.label = label ? CGRect(x: 2, y: icon.maxY + 4, width: width - 4, height: lineHeight) : nil
        size = CGSize(width: width, height: (self.label?.maxY ?? icon.maxY) + pad)
    }

    public init(_ options: AppIconOptions) { self.init(iconSize: options.iconSize, label: options.label) }
}

/// Splitting a launcher into single app icons (pure, for tests).
public enum AppIconLayout {
    /// The options for each app of `set` when it is split into single icons: same icon size and names as the set.
    public static func options(for set: LauncherSet) -> [AppIconOptions] {
        set.apps.map { AppIconOptions(app: $0, iconSize: set.iconSize, label: set.labels, set: set.id) }
    }

    /// Positions for the apps of `set`, in the set's grid order (its columns, and its spacing between icons),
    /// starting at `origin` (the launcher widget's top-left). Each icon is kept inside `visible` when given.
    /// Rows grow as needed, so every app gets a place even when the launcher shows fixed rows.
    public static func placements(for set: LauncherSet, origin: WidgetPlacement, visible: CGSize? = nil) -> [WidgetPlacement] {
        let geo = AppIconGeometry(iconSize: set.iconSize, label: set.labels)
        let columns = max(1, set.columns)
        // The launcher's cell pitch, but never so tight that the icon windows overlap.
        let launcher = LauncherGeometry(set: set, look: .iconsOnly)
        let stepX = max(geo.size.width, launcher.cellSize.width)
        let stepY = max(geo.size.height, launcher.cellSize.height)
        return set.apps.indices.map { i in
            let p = WidgetPlacement(x: origin.x + Double(i % columns) * stepX, y: origin.y + Double(i / columns) * stepY)
            guard let visible else { return p }
            return WidgetLayout.snap(p, size: geo.size, grid: 1, in: visible)
        }
    }
}
