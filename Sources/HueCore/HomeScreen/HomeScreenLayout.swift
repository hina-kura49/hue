import Foundation
import CoreGraphics

// The Home Screen: an iPhone-style arrangement of app icons (and a few glass tiles) that Hue renders into ONE
// picture at the display's exact pixel size and sets as the desktop picture. A transparent "link layer" of small
// windows then sits exactly over the drawn icons so clicking an icon opens its app.

/// Where a block of icons (or a tile) is pinned on the screen. Offsets push it inward from that edge or corner.
public enum HomeAnchor: String, Codable, CaseIterable, Sendable, Identifiable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .topLeft: L("Top left")
        case .top: L("Top")
        case .topRight: L("Top right")
        case .left: L("Left")
        case .center: L("Center")
        case .right: L("Right")
        case .bottomLeft: L("Bottom left")
        case .bottom: L("Bottom")
        case .bottomRight: L("Bottom right")
        }
    }

    /// Horizontal and vertical alignment: -1 leading/top, 0 center, 1 trailing/bottom.
    var alignment: (x: Int, y: Int) {
        switch self {
        case .topLeft: (-1, -1)
        case .top: (0, -1)
        case .topRight: (1, -1)
        case .left: (-1, 0)
        case .center: (0, 0)
        case .right: (1, 0)
        case .bottomLeft: (-1, 1)
        case .bottom: (0, 1)
        case .bottomRight: (1, 1)
        }
    }
}

/// What fills the picture behind the icons.
public struct HomeBackground: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case photo, color, gradient }
    public var kind: Kind
    /// Image file for `.photo` (scaled to fill the screen, centered).
    public var photo: String?
    public var color: RGBA
    /// Bottom color for `.gradient`.
    public var color2: RGBA

    public init(kind: Kind = .gradient, photo: String? = nil, color: RGBA = RGBA(hex: "#1d2440"), color2: RGBA = RGBA(hex: "#07080f")) {
        self.kind = kind; self.photo = photo; self.color = color; self.color2 = color2
    }

    public static func photo(_ path: String) -> HomeBackground { HomeBackground(kind: .photo, photo: path) }
}

/// A block of app icons laid out in a grid (or a single dock-like row).
public struct HomeIconGroup: Codable, Hashable, Sendable, Identifiable {
    /// An entry in `apps` that leaves an empty cell (a spacer that groups icons, like the Dock's spacer tiles).
    public static let spacer = ""

    public var id: UUID
    /// App bundle paths, in reading order. `HomeIconGroup.spacer` leaves a cell empty.
    public var apps: [String]
    public var columns: Int
    public var anchor: HomeAnchor
    /// Points from the anchored edges toward the middle of the screen.
    public var offsetX: Double
    public var offsetY: Double
    /// Draws a frosted glass panel behind the icons.
    public var panel: Bool
    /// A dock-like row: one row, no labels, a rounder panel.
    public var dock: Bool

    public init(id: UUID = UUID(), apps: [String], columns: Int = 4, anchor: HomeAnchor = .topLeft,
                offsetX: Double = 48, offsetY: Double = 64, panel: Bool = false, dock: Bool = false) {
        self.id = id; self.apps = apps; self.columns = columns; self.anchor = anchor
        self.offsetX = offsetX; self.offsetY = offsetY; self.panel = panel; self.dock = dock
    }

    /// Columns actually used: a dock is one row as wide as its apps.
    public var effectiveColumns: Int { dock ? max(1, apps.count) : max(1, min(columns, max(1, apps.count))) }
    public var rows: Int { apps.isEmpty ? 0 : (apps.count + effectiveColumns - 1) / effectiveColumns }
}

/// A glass tile that is not an app, like a widget on the iPhone home screen.
public struct HomeTile: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Time with the date under it.
        case clock
        /// Weekday and day of the month.
        case date
    }
    public var id: UUID
    public var kind: Kind
    public var anchor: HomeAnchor
    public var offsetX: Double
    public var offsetY: Double
    public var width: Double
    public var height: Double

    public init(id: UUID = UUID(), kind: Kind = .clock, anchor: HomeAnchor = .topRight, offsetX: Double = 48,
                offsetY: Double = 64, width: Double = 300, height: Double = 150) {
        self.id = id; self.kind = kind; self.anchor = anchor; self.offsetX = offsetX; self.offsetY = offsetY
        self.width = width; self.height = height
    }
}

/// The whole design of a Home Screen. Sizes are in points; Hue multiplies them by the display's scale.
public struct HomeScreenLayout: Codable, Hashable, Sendable {
    public var version: Int
    public var background: HomeBackground
    /// Edge of an icon, in points.
    public var iconSize: Double
    /// Gap between icons (between cells, not counting labels).
    public var spacingX: Double
    public var spacingY: Double
    /// App names under the icons (never in dock rows).
    public var labels: Bool
    /// Hue style for the icons (`.original` keeps the apps' own icons).
    public var iconStyle: IconStyle
    public var iconColor: RGBA
    public var groups: [HomeIconGroup]
    public var tiles: [HomeTile]
    /// Hide the files on the desktop (Finder's CreateDesktop) while the Home Screen is on.
    public var hideDesktopFiles: Bool
    public var dock: DockSettings

    public init(background: HomeBackground = HomeBackground(), iconSize: Double = 64, spacingX: Double = 30, spacingY: Double = 20,
                labels: Bool = true, iconStyle: IconStyle = .original, iconColor: RGBA = .white,
                groups: [HomeIconGroup] = [], tiles: [HomeTile] = [], hideDesktopFiles: Bool = false, dock: DockSettings = DockSettings()) {
        version = 1
        self.background = background; self.iconSize = iconSize; self.spacingX = spacingX; self.spacingY = spacingY
        self.labels = labels; self.iconStyle = iconStyle; self.iconColor = iconColor; self.groups = groups; self.tiles = tiles
        self.hideDesktopFiles = hideDesktopFiles; self.dock = dock
    }

    private enum CodingKeys: String, CodingKey {
        case version, background, iconSize, spacingX, spacingY, labels, iconStyle, iconColor, groups, tiles, hideDesktopFiles, dock
    }

    /// Missing keys fall back to the defaults, so hand-written layout files can stay short.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HomeScreenLayout()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        background = try c.decodeIfPresent(HomeBackground.self, forKey: .background) ?? d.background
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? d.iconSize
        spacingX = try c.decodeIfPresent(Double.self, forKey: .spacingX) ?? d.spacingX
        spacingY = try c.decodeIfPresent(Double.self, forKey: .spacingY) ?? d.spacingY
        labels = try c.decodeIfPresent(Bool.self, forKey: .labels) ?? d.labels
        iconStyle = try c.decodeIfPresent(IconStyle.self, forKey: .iconStyle) ?? d.iconStyle
        iconColor = try c.decodeIfPresent(RGBA.self, forKey: .iconColor) ?? d.iconColor
        groups = try c.decodeIfPresent([HomeIconGroup].self, forKey: .groups) ?? []
        tiles = try c.decodeIfPresent([HomeTile].self, forKey: .tiles) ?? []
        hideDesktopFiles = try c.decodeIfPresent(Bool.self, forKey: .hideDesktopFiles) ?? false
        dock = try c.decodeIfPresent(DockSettings.self, forKey: .dock) ?? DockSettings()
    }

    /// Every app in the layout, once, in order.
    public var allApps: [String] {
        var seen = Set<String>()
        return groups.flatMap(\.apps).filter { $0 != HomeIconGroup.spacer && seen.insert($0).inserted }
    }

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    public static func decode(_ data: Data) throws -> HomeScreenLayout {
        try JSONDecoder().decode(HomeScreenLayout.self, from: data)
    }
}

// MARK: - Presets

public extension HomeScreenLayout {
    /// The ready-made arrangements offered in the app (and by `huectl home sample`).
    enum Preset: String, CaseIterable, Sendable, Identifiable {
        /// A labeled grid on the left with a clock tile above it.
        case grid
        /// Icons spread over the middle with a dock row at the bottom (iPhone-like).
        case dock
        /// One glass panel of icons on the right; the rest of the picture stays free.
        case panel

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .grid: L("Grid with clock")
            case .dock: L("Grid and dock row")
            case .panel: L("Side panel")
            }
        }
    }

    /// A layout for `apps` in the given arrangement.
    static func preset(_ preset: Preset, apps: [String], background: HomeBackground = HomeBackground()) -> HomeScreenLayout {
        switch preset {
        case .grid:
            return HomeScreenLayout(background: background, iconSize: 72, spacingX: 34, spacingY: 18, labels: true,
                                    groups: [HomeIconGroup(apps: apps, columns: 4, anchor: .topLeft, offsetX: 64, offsetY: 262)],
                                    tiles: [HomeTile(kind: .clock, anchor: .topLeft, offsetX: 64, offsetY: 64, width: 402, height: 168)])
        case .dock:
            let dockCount = min(4, max(0, apps.count - 1))
            let main = Array(apps.dropLast(dockCount)), favorites = Array(apps.suffix(dockCount))
            var groups = [HomeIconGroup(apps: main, columns: 6, anchor: .top, offsetX: 0, offsetY: 150)]
            if !favorites.isEmpty {
                groups.append(HomeIconGroup(apps: favorites, anchor: .bottom, offsetX: 0, offsetY: 96, panel: true, dock: true))
            }
            return HomeScreenLayout(background: background, iconSize: 76, spacingX: 52, spacingY: 44, labels: false,
                                    iconStyle: .clear, groups: groups,
                                    tiles: [HomeTile(kind: .date, anchor: .top, offsetX: 0, offsetY: 56, width: 240, height: 64)],
                                    dock: DockSettings(mode: .autoHide))
        case .panel:
            return HomeScreenLayout(background: background, iconSize: 64, spacingX: 26, spacingY: 26, labels: false,
                                    groups: [HomeIconGroup(apps: Array(apps.prefix(8)), columns: 2, anchor: .right, offsetX: 64, offsetY: 0, panel: true)],
                                    dock: DockSettings(mode: .minimal, favorites: Array(apps.prefix(3)), staticOnly: false, tileSize: 40))
        }
    }
}
