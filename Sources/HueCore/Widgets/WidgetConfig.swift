import Foundation
import CoreGraphics

/// Widget sizes on Hue's desktop grid. One grid unit is `WidgetBoard.unit` points.
public enum WidgetSize: String, Codable, CaseIterable, Sendable, Identifiable {
    case small, medium, large
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .small: L("Small")
        case .medium: L("Medium")
        case .large: L("Large")
        }
    }
    /// Size in grid units (like iOS: small is square, medium is two smalls wide, large is a 2x2 block).
    public var units: (w: Int, h: Int) {
        switch self {
        case .small: (2, 2)
        case .medium: (4, 2)
        case .large: (4, 4)
        }
    }
    public func points(unit: Double = WidgetBoard.unit, gap: Double = WidgetBoard.gap) -> CGSize {
        CGSize(width: Double(units.w) * unit - gap, height: Double(units.h) * unit - gap)
    }
}

/// Where a widget sits on one display: the top-left corner, in points from the top-left of the display's
/// visible frame (so it survives menu bar / Dock changes and different resolutions).
public struct WidgetPlacement: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// One widget the user added.
public struct WidgetInstance: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// The widget module's id (e.g. "clock", "weather", "command").
    public var kind: String
    public var size: WidgetSize
    /// Values for the module's settings schema, keyed by field key.
    public var options: [String: String]
    /// A Hue theme id to style this widget with instead of the active theme.
    public var themeOverride: String?
    /// Optional background picture (a file in the custom-images folder).
    public var background: String?
    /// Position per display (key: display UUID).
    public var placements: [String: WidgetPlacement]
    /// The display it was last placed on.
    public var display: String?
    /// Exact size in points for widgets whose size follows their content (app launchers), instead of `size`.
    public var customSize: CGSize?

    public init(id: UUID = UUID(), kind: String, size: WidgetSize, options: [String: String] = [:],
                themeOverride: String? = nil, background: String? = nil,
                placements: [String: WidgetPlacement] = [:], display: String? = nil) {
        self.id = id; self.kind = kind; self.size = size; self.options = options
        self.themeOverride = themeOverride; self.background = background
        self.placements = placements; self.display = display
    }

    /// The widget's size in points on the desktop.
    public var points: CGSize { customSize ?? size.points() }
}

/// All desktop widget settings, saved as `widgets.json` next to Hue's other files.
public struct WidgetBoard: Codable, Hashable, Sendable {
    public static let unit: Double = 80
    public static let gap: Double = 16
    public static let currentVersion = 1

    public var version: Int = WidgetBoard.currentVersion
    /// Master switch: show the widgets on the desktop.
    public var visible: Bool = true
    /// Below the desktop icons and ignoring the mouse (true), or above the icons and clickable (false).
    public var clickThrough: Bool = true
    /// Snap step when dragging in edit mode, in points.
    public var grid: Double = 20
    public var widgets: [WidgetInstance] = []
    /// Declarative widgets (JSON + command/HTTP data source) the user added and approved.
    public var commands: [CommandWidgetSpec] = []
    /// The lock screen saver's settings.
    public var saver = SaverSettings()
    /// App launcher sets, shown by launcher widgets and the Home overlay.
    public var launchers: [LauncherSet] = []
    /// The shortcut that opens the Home overlay.
    public var launcherHotkey = HotkeySetting()
    /// The optional effect layer over the desktop picture.
    public var desktopFilter = DesktopFilter()

    public init() {}

    enum CodingKeys: String, CodingKey { case version, visible, clickThrough, grid, widgets, commands, saver, launchers, launcherHotkey, desktopFilter }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? true
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? true
        grid = try c.decodeIfPresent(Double.self, forKey: .grid) ?? 20
        widgets = try c.decodeIfPresent([WidgetInstance].self, forKey: .widgets) ?? []
        commands = try c.decodeIfPresent([CommandWidgetSpec].self, forKey: .commands) ?? []
        saver = (try? c.decodeIfPresent(SaverSettings.self, forKey: .saver)) ?? SaverSettings()
        launchers = (try? c.decodeIfPresent([LauncherSet].self, forKey: .launchers)) ?? []
        launcherHotkey = (try? c.decodeIfPresent(HotkeySetting.self, forKey: .launcherHotkey)) ?? HotkeySetting()
        desktopFilter = (try? c.decodeIfPresent(DesktopFilter.self, forKey: .desktopFilter)) ?? DesktopFilter()
    }
}

/// Loads and saves the widget board.
public final class WidgetBoardStore {
    public let directory: URL
    public var fileURL: URL { directory.appendingPathComponent("widgets.json") }

    public init(directory: URL = IconStore.defaultDirectory) { self.directory = directory }

    public func load() -> WidgetBoard {
        guard let data = try? Data(contentsOf: fileURL),
              let board = try? JSONDecoder().decode(WidgetBoard.self, from: data) else { return WidgetBoard() }
        return board
    }

    public func save(_ board: WidgetBoard) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(board).write(to: fileURL, options: .atomic)
    }
}

/// Layout math for the desktop grid (pure, for tests).
public enum WidgetLayout {
    /// Rounds a placement to the grid and keeps the whole widget inside the display's visible area.
    public static func snap(_ p: WidgetPlacement, size: CGSize, grid: Double, in visible: CGSize) -> WidgetPlacement {
        let g = max(1, grid)
        func clamp(_ v: Double, _ maxV: Double) -> Double { min(max(v, 0), max(0, maxV)) }
        let x = clamp((p.x / g).rounded() * g, visible.width - size.width)
        let y = clamp((p.y / g).rounded() * g, visible.height - size.height)
        return WidgetPlacement(x: x, y: y)
    }

    /// The first free slot, filling columns from the top-right corner (where macOS keeps its own widgets free).
    public static func firstFree(size: CGSize, taken: [CGRect], in visible: CGSize, margin: Double = 24,
                                 grid: Double = 20) -> WidgetPlacement {
        let step = max(grid, 10)
        var x = visible.width - margin - size.width
        while x >= margin - 0.5 {
            var y = margin
            while y + size.height <= visible.height - margin + 0.5 {
                let r = CGRect(x: x, y: y, width: size.width, height: size.height)
                if !taken.contains(where: { $0.insetBy(dx: -8, dy: -8).intersects(r) }) {
                    return snap(WidgetPlacement(x: x, y: y), size: size, grid: grid, in: visible)
                }
                y += step
            }
            x -= step
        }
        return WidgetPlacement(x: margin, y: margin)
    }
}

/// Moving a widget by dragging it directly, like macOS desktop widgets (pure, for tests).
/// Rects use AppKit's global coordinates: origin at the bottom-left of the main display, y going up.
public enum WidgetDrag {
    /// How far (points) the pointer must move before a press becomes a drag. Shorter presses stay clicks.
    public static let threshold: Double = 4

    /// True once the pointer has moved far enough from where it was pressed.
    public static func hasStarted(from start: CGPoint, to current: CGPoint, threshold: Double = threshold) -> Bool {
        hypot(current.x - start.x, current.y - start.y) >= threshold
    }

    /// A display a widget can be dropped on.
    public struct Display: Equatable, Sendable {
        public var key: String
        public var frame: CGRect
        public var visibleFrame: CGRect
        public init(key: String, frame: CGRect, visibleFrame: CGRect) {
            self.key = key; self.frame = frame; self.visibleFrame = visibleFrame
        }
    }

    /// Where a widget dropped at `frame` lands: the display under its center (else the one it overlaps most,
    /// else the nearest), and its position there, kept fully inside the visible area and rounded to `grid`
    /// (1 = free placement).
    public static func drop(frame: CGRect, on displays: [Display], grid: Double = 1) -> (key: String, placement: WidgetPlacement)? {
        guard let display = display(for: frame, among: displays) else { return nil }
        let vf = display.visibleFrame
        let raw = WidgetPlacement(x: frame.minX - vf.minX, y: vf.maxY - frame.maxY)
        return (display.key, WidgetLayout.snap(raw, size: frame.size, grid: grid, in: vf.size))
    }

    /// The display a widget at `frame` belongs to.
    public static func display(for frame: CGRect, among displays: [Display]) -> Display? {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let d = displays.first(where: { $0.frame.contains(center) }) { return d }
        func overlap(_ d: Display) -> Double {
            let r = d.frame.intersection(frame)
            return r.isNull ? 0 : r.width * r.height
        }
        if let d = displays.max(by: { overlap($0) < overlap($1) }), overlap(d) > 0 { return d }
        func distance(_ d: Display) -> Double {
            let dx = max(d.frame.minX - center.x, 0, center.x - d.frame.maxX)
            let dy = max(d.frame.minY - center.y, 0, center.y - d.frame.maxY)
            return hypot(dx, dy)
        }
        return displays.min(by: { distance($0) < distance($1) })
    }

    /// The window frame (global coordinates) for a placement on a display's visible area.
    public static func windowFrame(_ p: WidgetPlacement, size: CGSize, in visibleFrame: CGRect) -> CGRect {
        CGRect(x: visibleFrame.minX + p.x, y: visibleFrame.maxY - p.y - size.height, width: size.width, height: size.height)
    }
}
