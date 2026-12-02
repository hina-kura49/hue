import Foundation
import CoreGraphics
import AppKit

// App launchers: named sets of apps ("Dev", "Media"…) shown as icon grids in desktop widgets and in the
// Home overlay that opens on a global hotkey. Saved in widgets.json together with the other widgets.

/// One named set of apps and how its grid is laid out.
public struct LauncherSet: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// App bundle paths, in order.
    public var apps: [String]
    /// Icons per row.
    public var columns: Int
    /// Rows shown in a desktop widget; 0 grows with the apps.
    public var rows: Int
    /// Icon edge in points.
    public var iconSize: Double
    /// Space between icons in points.
    public var spacing: Double
    /// App names under the icons.
    public var labels: Bool
    /// The set's name above the grid in desktop widgets.
    public var showTitle: Bool

    public static let columnRange = 1...12
    public static let rowRange = 0...12
    public static let iconSizeRange = 32.0...128.0
    public static let spacingRange = 4.0...48.0

    public init(id: UUID = UUID(), name: String, apps: [String] = [], columns: Int = 4, rows: Int = 0,
                iconSize: Double = 56, spacing: Double = 22, labels: Bool = true, showTitle: Bool = true) {
        self.id = id; self.name = name; self.apps = apps; self.columns = columns; self.rows = rows
        self.iconSize = iconSize; self.spacing = spacing; self.labels = labels; self.showTitle = showTitle
        clamp()
    }

    private enum CodingKeys: String, CodingKey { case id, name, apps, columns, rows, iconSize, spacing, labels, showTitle }

    /// Missing keys fall back to the defaults and out-of-range values are clamped, so hand-edited files load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LauncherSet(name: "")
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
        columns = try c.decodeIfPresent(Int.self, forKey: .columns) ?? d.columns
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? d.rows
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? d.iconSize
        spacing = try c.decodeIfPresent(Double.self, forKey: .spacing) ?? d.spacing
        labels = try c.decodeIfPresent(Bool.self, forKey: .labels) ?? d.labels
        showTitle = try c.decodeIfPresent(Bool.self, forKey: .showTitle) ?? d.showTitle
        clamp()
    }

    /// Keeps every value in its range and drops empty or repeated apps.
    public mutating func clamp() {
        columns = min(max(columns, Self.columnRange.lowerBound), Self.columnRange.upperBound)
        rows = min(max(rows, Self.rowRange.lowerBound), Self.rowRange.upperBound)
        iconSize = min(max(iconSize, Self.iconSizeRange.lowerBound), Self.iconSizeRange.upperBound)
        spacing = min(max(spacing, Self.spacingRange.lowerBound), Self.spacingRange.upperBound)
        var seen = Set<String>()
        apps = apps.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Adds apps at `index` (the end when nil). Apps already in the set move to the new place instead of
    /// appearing twice. Returns the paths that were actually new.
    @discardableResult
    public mutating func insert(_ paths: [String], at index: Int? = nil) -> [String] {
        let incoming = paths.reduce(into: [String]()) { out, p in if !p.isEmpty, !out.contains(p) { out.append(p) } }
        var target = min(max(index ?? apps.count, 0), apps.count)
        // Removing apps that sit before the insertion point shifts it left.
        target -= apps.prefix(target).filter { incoming.contains($0) }.count
        let added = incoming.filter { !apps.contains($0) }
        apps.removeAll { incoming.contains($0) }
        apps.insert(contentsOf: incoming, at: min(target, apps.count))
        return added
    }

    public mutating func remove(_ path: String) { apps.removeAll { $0 == path } }

    /// Moves the app at `from` so it ends up at index `to` (clamped).
    public mutating func move(from: Int, to: Int) {
        guard apps.indices.contains(from) else { return }
        let app = apps.remove(at: from)
        apps.insert(app, at: min(max(to, 0), apps.count))
    }

    /// Moves an app one place earlier (-1) or later (+1).
    public mutating func shift(_ path: String, by delta: Int) {
        guard let i = apps.firstIndex(of: path) else { return }
        move(from: i, to: i + delta)
    }
}

/// How a launcher widget looks on the desktop.
public enum LauncherLook: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Just the icons and their names, like neatly arranged desktop icons (the default).
    case iconsOnly
    /// A frosted glass panel like Hue's other widgets.
    case glass

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .iconsOnly: L("Icons only")
        case .glass: L("Glass panel")
        }
    }
    public static let optionKey = "look"
    public static let `default` = LauncherLook.iconsOnly
    public init(option: String?) { self = option.flatMap(LauncherLook.init(rawValue:)) ?? .default }
}

// MARK: - Grid geometry

/// Where everything of a launcher widget goes, in points from its top-left corner. The widget window has
/// exactly `size`, the icons are drawn into `cells`, and drops use `insertionIndex(at:)`, so all three agree.
public struct LauncherGeometry: Sendable, Equatable {
    public struct Cell: Sendable, Equatable {
        public var index: Int
        /// The whole clickable cell (icon and name), also the hover highlight.
        public var frame: CGRect
        public var icon: CGRect
        public var label: CGRect?
    }

    public let size: CGSize
    public let padding: CGFloat
    /// Height of the title row (0 without a title).
    public let titleHeight: CGFloat
    public let columns: Int
    public let rows: Int
    public let cellSize: CGSize
    public let labelFontSize: CGFloat
    /// One cell per shown app, in order. Apps beyond `columns * rows` (when rows are fixed) are not shown.
    public let cells: [Cell]

    public init(set: LauncherSet, look: LauncherLook, appCount: Int? = nil) {
        let count = appCount ?? set.apps.count
        let s = CGFloat(set.iconSize), g = CGFloat(set.spacing)
        columns = max(1, set.columns)
        rows = set.rows > 0 ? set.rows : max(1, (count + columns - 1) / columns)
        labelFontSize = (min(13, max(11, s * 0.2)) * 2).rounded() / 2
        let lineHeight = (labelFontSize * 1.3).rounded(.up)
        let labelGap: CGFloat = 5
        let labelHeight = set.labels ? labelGap + lineHeight : 0
        padding = look == .glass ? max(14, (s * 0.3).rounded()) : 6
        titleHeight = set.showTitle && !set.name.trimmingCharacters(in: .whitespaces).isEmpty ? 26 : 0
        cellSize = CGSize(width: s + g, height: s + labelHeight + g * 0.6)
        size = CGSize(width: 2 * padding + CGFloat(columns) * cellSize.width,
                      height: 2 * padding + titleHeight + CGFloat(rows) * cellSize.height)
        let shown = min(count, columns * rows)
        var cells: [Cell] = []
        for i in 0..<shown {
            let col = i % columns, row = i / columns
            let frame = CGRect(x: padding + CGFloat(col) * cellSize.width, y: padding + titleHeight + CGFloat(row) * cellSize.height,
                               width: cellSize.width, height: cellSize.height)
            let icon = CGRect(x: frame.minX + g / 2, y: frame.minY + g * 0.3, width: s, height: s)
            let label = set.labels ? CGRect(x: frame.minX + 2, y: icon.maxY + labelGap, width: frame.width - 4, height: lineHeight) : nil
            cells.append(Cell(index: i, frame: frame, icon: icon, label: label))
        }
        self.cells = cells
    }

    /// The cell under a point, if any.
    public func cell(at p: CGPoint) -> Cell? { cells.first { $0.frame.contains(p) } }

    /// Where apps dropped at `p` are inserted: before the cell under the pointer when it is on the cell's left
    /// half, after it on the right half. Below or after the last icon it is the end.
    public func insertionIndex(at p: CGPoint, appCount: Int) -> Int {
        let x = (p.x - padding) / cellSize.width
        let y = (p.y - padding - titleHeight) / cellSize.height
        let row = min(max(Int(y.rounded(.down)), 0), rows - 1)
        let col = min(max(Int(x.rounded()), 0), columns)
        return min(max(row * columns + col, 0), appCount)
    }
}

// MARK: - Search

/// Type-to-filter for the Home overlay.
public enum LauncherSearch {
    /// Apps whose name matches `query`, best first: names starting with it, then a word starting with it, then
    /// any other match. Case and accents are ignored. An empty query returns the apps unchanged.
    public static func filter(_ apps: [(path: String, name: String)], query: String) -> [String] {
        let q = normalize(query)
        guard !q.isEmpty else { return apps.map(\.path) }
        var ranked: [(rank: Int, order: Int, path: String)] = []
        var seen = Set<String>()
        for (order, app) in apps.enumerated() where seen.insert(app.path).inserted {
            let n = normalize(app.name)
            let rank: Int
            if n.hasPrefix(q) { rank = 0 }
            else if n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { rank = 1 }
            else if n.contains(q) { rank = 2 }
            else { continue }
            ranked.append((rank, order, app.path))
        }
        return ranked.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }.map(\.path)
    }

    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - App names and icons

public enum LauncherApps {
    /// The app's display name without ".app".
    public static func name(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// True for an application bundle that exists.
    public static func isApp(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return path.hasSuffix(".app") && FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    /// Finds apps by name in the usual folders (for samples and huectl).
    public static func find(_ name: String) -> String? {
        let roots = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications",
                     "/System/Applications/Utilities", "/Applications/Utilities"]
        return roots.map { "\($0)/\(name).app" }.first(where: isApp)
    }

    /// A first set for people who have none yet: a few common apps that exist on this Mac.
    public static var starterApps: [String] {
        ["Safari", "Mail", "Calendar", "Notes", "Music", "Photos", "Messages", "System Settings"].compactMap(find)
    }

    /// The icon as macOS shows it now (so icons Hue restyled appear restyled). Symlinked apps such as
    /// /Applications/Safari.app are resolved first, otherwise the icon would carry the alias arrow.
    public static func currentIcon(_ path: String, pixels: Int) -> CGImage? {
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard FileManager.default.fileExists(atPath: real) else { return nil }
        return NSWorkspace.shared.icon(forFile: real).squareCGImage(size: pixels)
    }

    /// The icon drawn in a Hue style without applying it (previews). `.original` is the current icon.
    public static func styledIcon(_ path: String, style: IconStyle, color: RGBA = .white, pixels: Int) -> CGImage? {
        guard style != .original else { return currentIcon(path, pixels: pixels) }
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard FileManager.default.fileExists(atPath: real) else { return nil }
        let src = IconApplier.sourceIcon(for: real, store: IconStore())
        // A flat, nearly one-color icon would become an empty glass plate: keep its own look.
        if style.usesPlate, case let q = GlassQuality.assess(src), q.isLow, q.colorVariance < 0.01 {
            return currentIcon(real, pixels: pixels)
        }
        var s = IconSettings(style: style, primary: color)
        if style == .tinted { s.primary = Theme.tintedColor }
        return IconRenderer.render(src, settings: s, size: max(256, pixels))
    }
}
