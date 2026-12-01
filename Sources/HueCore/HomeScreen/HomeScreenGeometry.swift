import Foundation
import CoreGraphics

/// Where everything of a Home Screen goes, in whole pixels of the rendered picture (origin top-left).
///
/// The renderer draws icons into exactly these rectangles and the link layer turns the same rectangles into
/// screen coordinates, so a click lands on the icon that is drawn there. Everything is rounded to whole pixels
/// once, here, so the two can never drift apart.
public struct HomeScreenGeometry: Sendable {
    public struct Icon: Hashable, Sendable {
        public var app: String
        public var groupID: UUID
        /// Index in the group's `apps`.
        public var index: Int
        /// The icon image.
        public var icon: CGRect
        /// The name under the icon, when labels are on.
        public var label: CGRect?
        /// The clickable area: the icon and its label (the smallest rectangle around both).
        public var hotspot: CGRect
    }

    public struct Panel: Hashable, Sendable {
        public var groupID: UUID
        public var rect: CGRect
        public var cornerRadius: CGFloat
        public var dock: Bool
    }

    public struct Tile: Hashable, Sendable {
        public var tile: HomeTile
        public var rect: CGRect
        public var cornerRadius: CGFloat
    }

    public let width: Int
    public let height: Int
    /// Pixels per point.
    public let scale: Double
    public let icons: [Icon]
    public let panels: [Panel]
    public let tiles: [Tile]
    /// Label font size in pixels.
    public let labelFontSize: CGFloat

    public init(layout: HomeScreenLayout, width: Int, height: Int, scale: Double) {
        self.width = width; self.height = height; self.scale = scale
        let s = scale
        func px(_ v: Double) -> CGFloat { CGFloat((v * s).rounded()) }
        let iconPx = px(layout.iconSize)
        let sx = px(layout.spacingX), sy = px(layout.spacingY)
        let font = CGFloat((max(11, layout.iconSize * 0.17) * s).rounded())
        let labelGap = px(6)
        labelFontSize = font

        var icons: [Icon] = [], panels: [Panel] = [], tiles: [Tile] = []
        for group in layout.groups where !group.apps.isEmpty {
            let labelH: CGFloat = layout.labels && !group.dock ? labelGap + (font * 1.35).rounded() : 0
            let pad: CGFloat = group.panel ? px(max(14, layout.iconSize * (group.dock ? 0.26 : 0.36))) : 0
            let cols = group.effectiveColumns, rows = group.rows
            let gapX = group.dock ? px(max(12, layout.iconSize * 0.3)) : sx
            let contentW = CGFloat(cols) * iconPx + CGFloat(cols - 1) * gapX
            let contentH = CGFloat(rows) * (iconPx + labelH) + CGFloat(rows - 1) * sy
            let frame = Self.place(size: CGSize(width: contentW + 2 * pad, height: contentH + 2 * pad), anchor: group.anchor,
                                   offset: CGPoint(x: px(group.offsetX), y: px(group.offsetY)), width: width, height: height)
            if group.panel {
                panels.append(Panel(groupID: group.id, rect: frame,
                                    cornerRadius: group.dock ? (pad + iconPx * 0.225).rounded() : (pad * 1.25).rounded(), dock: group.dock))
            }
            for (i, app) in group.apps.enumerated() where app != HomeIconGroup.spacer {
                let col = i % cols, row = i / cols
                let x = frame.minX + pad + CGFloat(col) * (iconPx + gapX)
                let y = frame.minY + pad + CGFloat(row) * (iconPx + labelH + sy)
                let icon = CGRect(x: x, y: y, width: iconPx, height: iconPx)
                var label: CGRect?
                if labelH > 0 {
                    // Labels may be wider than the icon (half the gap on each side), like on iOS.
                    let lw = iconPx + max(0, sx - px(4))
                    label = CGRect(x: (x + iconPx / 2 - lw / 2).rounded(), y: y + iconPx + labelGap, width: lw, height: labelH - labelGap)
                }
                icons.append(Icon(app: app, groupID: group.id, index: i, icon: icon, label: label,
                                  hotspot: label.map { icon.union($0) } ?? icon))
            }
        }
        for tile in layout.tiles {
            let rect = Self.place(size: CGSize(width: px(tile.width), height: px(tile.height)), anchor: tile.anchor,
                                  offset: CGPoint(x: px(tile.offsetX), y: px(tile.offsetY)), width: width, height: height)
            tiles.append(Tile(tile: tile, rect: rect, cornerRadius: px(min(30, tile.height * 0.22))))
        }
        self.icons = icons; self.panels = panels; self.tiles = tiles
    }

    /// Pins a box of `size` to `anchor`, `offset` pixels inward, on whole pixels.
    static func place(size: CGSize, anchor: HomeAnchor, offset: CGPoint, width: Int, height: Int) -> CGRect {
        let W = CGFloat(width), H = CGFloat(height)
        let a = anchor.alignment
        let x: CGFloat = a.x < 0 ? offset.x : a.x > 0 ? W - size.width - offset.x : ((W - size.width) / 2).rounded() + offset.x
        let y: CGFloat = a.y < 0 ? offset.y : a.y > 0 ? H - size.height - offset.y : ((H - size.height) / 2).rounded() + offset.y
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// The icon under a point of the picture (pixels, top-left origin), if any.
    public func icon(at point: CGPoint) -> Icon? { icons.first { $0.hotspot.contains(point) } }

    /// Converts a rectangle of the picture (pixels, top-left origin) to AppKit screen coordinates (points,
    /// bottom-left origin) for a display whose frame is `screenFrame`. The picture covers the whole display.
    public func screenRect(_ r: CGRect, screenFrame: CGRect) -> CGRect {
        let kx = screenFrame.width / CGFloat(width), ky = screenFrame.height / CGFloat(height)
        return CGRect(x: screenFrame.minX + r.minX * kx, y: screenFrame.maxY - r.maxY * ky,
                      width: r.width * kx, height: r.height * ky)
    }

    /// The inverse of `screenRect`: an AppKit screen point back to picture pixels.
    public func picturePoint(_ p: CGPoint, screenFrame: CGRect) -> CGPoint {
        CGPoint(x: (p.x - screenFrame.minX) * CGFloat(width) / screenFrame.width,
                y: (screenFrame.maxY - p.y) * CGFloat(height) / screenFrame.height)
    }
}
