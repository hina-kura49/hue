import SwiftUI
import Combine
import AppKit
import UniformTypeIdentifiers
import HueCore

// MARK: - Environment

/// What a launcher can do when it is live on the desktop. Previews and screenshots use the default (open only).
public struct LauncherActions: @unchecked Sendable {
    public var open: @MainActor (String) -> Void = { LauncherActions.launch($0) }
    public var insert: (@MainActor ([String], Int?) -> Void)?
    public var remove: (@MainActor (String) -> Void)?
    public var shift: (@MainActor (String, Int) -> Void)?
    public var edit: (@MainActor () -> Void)?
    public var addApps: (@MainActor () -> Void)?
    public var removeWidget: (@MainActor () -> Void)?
    public init() {}

    /// True when the launcher can be edited (on the desktop, not in a picture).
    public var isLive: Bool { insert != nil }

    /// Opens an app, or any other file or folder with its default app (folders open in Finder).
    @MainActor public static func launch(_ path: String) {
        let url = URL(fileURLWithPath: path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        switch DesktopItem.kind(of: path) {
        case .app: NSWorkspace.shared.openApplication(at: url, configuration: config)
        case .folder, .file: NSWorkspace.shared.open(url, configuration: config)
        case .none, .missing: NSSound.beep()
        }
    }

    @MainActor public static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

/// Supplies app icons. The default is the icon macOS shows now (so icons Hue restyled appear restyled);
/// previews can draw a Hue style instead.
public struct LauncherIconSource: @unchecked Sendable {
    public var image: (String, Int) -> CGImage?
    public init(_ image: @escaping (String, Int) -> CGImage?) { self.image = image }

    nonisolated(unsafe) private static var cache: [String: CGImage] = [:]
    private static let lock = NSLock()

    /// Current icons, cached per path and size until `clearCache()` (called when a theme is applied).
    public static let current = LauncherIconSource { path, px in
        let key = "\(px)|\(path)"
        lock.lock(); defer { lock.unlock() }
        if let c = cache[key] { return c }
        let img = LauncherApps.currentIcon(path, pixels: px)
        cache[key] = img
        return img
    }

    public static func clearCache() { lock.lock(); cache.removeAll(); lock.unlock() }

    /// Icons drawn in a Hue style without applying it.
    public static func styled(_ style: IconStyle) -> LauncherIconSource {
        var local: [String: CGImage] = [:]
        return LauncherIconSource { path, px in
            if let c = local["\(px)|\(path)"] { return c }
            let img = LauncherApps.styledIcon(path, style: style, pixels: px)
            local["\(px)|\(path)"] = img
            return img
        }
    }
}

private struct LauncherActionsKey: EnvironmentKey { static let defaultValue = LauncherActions() }
private struct LauncherIconsKey: EnvironmentKey { static let defaultValue = LauncherIconSource.current }
public extension EnvironmentValues {
    var launcherActions: LauncherActions {
        get { self[LauncherActionsKey.self] }
        set { self[LauncherActionsKey.self] = newValue }
    }
    var launcherIcons: LauncherIconSource {
        get { self[LauncherIconsKey.self] }
        set { self[LauncherIconsKey.self] = newValue }
    }
}

// MARK: - The widget module

/// A grid of app icons on the desktop. Its apps come from a launcher set (option "set"), its size follows the
/// grid (WidgetInstance.customSize), and it always takes clicks.
public struct LauncherWidget: HueWidget {
    public static let kind = "launcher"
    public static let setKey = "set"

    public init() {}
    public let id = LauncherWidget.kind
    public var name: String { L("App Launcher") }
    public var summary: String { L("Your apps in a grid: click to open, drop apps from Finder or the Dock to add.") }
    public let symbol = "square.grid.3x3.fill"
    public let sizes: [WidgetSize] = [.medium]
    public let interactive = true
    public var fields: [WidgetField] {
        [WidgetField(LauncherLook.optionKey, L("Look"),
                     .choice(LauncherLook.allCases.map { .init($0.rawValue, $0.label) }), default: LauncherLook.default.rawValue)]
    }

    public func showsPanel(_ ctx: WidgetContext) -> Bool { look(ctx) == .glass }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 24 * 3600 }
    public func load(_ ctx: WidgetContext) async throws -> Int { 0 }
    public func sample(_ ctx: WidgetContext) -> Int? { 0 }

    func look(_ ctx: WidgetContext) -> LauncherLook { LauncherLook(option: ctx.instance.options[LauncherLook.optionKey]) }

    /// The set the instance shows (a sample set in the gallery).
    public static func set(for ctx: WidgetContext) -> LauncherSet? {
        if let id = ctx.instance.options[setKey].flatMap(UUID.init(uuidString:)), let s = ctx.launchers.first(where: { $0.id == id }) {
            return s
        }
        return ctx.isSample ? sampleSet : nil
    }

    /// Shown in the gallery: common apps found on this Mac.
    public static var sampleSet: LauncherSet {
        LauncherSet(name: L("Favorites"), apps: Array(LauncherApps.starterApps.prefix(8)), columns: 4, iconSize: 48, spacing: 20)
    }

    public func body(_ value: Int?, ctx: WidgetContext) -> some View {
        LauncherWidgetView(set: Self.set(for: ctx) ?? LauncherSet(name: ""), look: look(ctx), theme: ctx.theme)
    }
}

// MARK: - Views

/// The icon grid of a launcher widget, laid out by LauncherGeometry.
public struct LauncherWidgetView: View {
    let set: LauncherSet
    let look: LauncherLook
    let theme: WidgetTheme
    @Environment(\.launcherActions) private var actions
    @Environment(\.widgetHover) private var hoverModel
    @State private var hovered: Int?
    @State private var dropIndex: Int?

    public init(set: LauncherSet, look: LauncherLook, theme: WidgetTheme) {
        self.set = set; self.look = look; self.theme = theme
    }

    public var body: some View {
        let geo = LauncherGeometry(set: set, look: look)
        ZStack(alignment: .topLeading) {
            if geo.titleHeight > 0 {
                Text(set.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textColor.opacity(look == .glass ? 0.85 : 1))
                    .lineLimit(1)
                    .modifier(LegibleShadow(on: look == .iconsOnly))
                    .frame(width: geo.size.width - 2 * geo.padding - 8, height: geo.titleHeight, alignment: .leading)
                    .position(x: geo.size.width / 2, y: geo.padding + geo.titleHeight / 2 - 2)
            }
            if set.apps.isEmpty {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.white.opacity(0.7))
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(look == .iconsOnly ? 0.18 : 0)))
                    .overlay(Text(L("Drop apps here")).font(.system(size: 12, weight: .medium)).modifier(LegibleShadow(on: true)))
                    .frame(width: geo.size.width - 2 * geo.padding, height: geo.size.height - 2 * geo.padding - geo.titleHeight)
                    .position(x: geo.size.width / 2, y: geo.padding + geo.titleHeight + (geo.size.height - 2 * geo.padding - geo.titleHeight) / 2)
            }
            ForEach(geo.cells, id: \.index) { cell in
                let app = set.apps[cell.index]
                LauncherCell(app: app, cell: cell, set: set, look: look, theme: theme, fontSize: geo.labelFontSize,
                             hovered: hovered == cell.index)
                    .onHover { inside in
                        if inside { hovered = cell.index } else if hovered == cell.index { hovered = nil }
                    }
                    .contextMenu { cellMenu(app) }
                    .position(x: cell.frame.midX, y: cell.frame.midY)
            }
            if let i = dropIndex { dropMarker(i, geo: geo) }
        }
        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        .onReceive(hoverModel?.$point.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { p in
            hovered = p.flatMap { geo.cell(at: $0)?.index }
        }
        .modifier(LiveLauncherModifiers(geometry: geo, count: set.apps.count, index: $dropIndex, actions: actions,
                                        menu: AnyView(backgroundMenu)))
    }

    /// A thin bar where dropped apps will go.
    private func dropMarker(_ i: Int, geo: LauncherGeometry) -> some View {
        let col = i % geo.columns, row = min(i / geo.columns, geo.rows - 1)
        let x = geo.padding + CGFloat(i == set.apps.count && col == 0 && i > 0 ? geo.columns : col) * geo.cellSize.width
        let r = i == set.apps.count && col == 0 && i > 0 ? row - 1 : row
        let y = geo.padding + geo.titleHeight + CGFloat(max(0, r)) * geo.cellSize.height
        return Capsule().fill(theme.accent.color).frame(width: 3, height: geo.cellSize.height * 0.8)
            .shadow(color: .black.opacity(0.3), radius: 2)
            .position(x: x, y: y + geo.cellSize.height / 2)
    }

    @ViewBuilder private func cellMenu(_ app: String) -> some View {
        Button(L("Open")) { actions.open(app) }
        Button(L("Show in Finder")) { LauncherActions.reveal(app) }
        if actions.isLive {
            Divider()
            if let shift = actions.shift {
                Button(L("Move Earlier")) { shift(app, -1) }.disabled(set.apps.first == app)
                Button(L("Move Later")) { shift(app, 1) }.disabled(set.apps.last == app)
            }
            if let remove = actions.remove { Button(L("Remove from Launcher")) { remove(app) } }
            Divider()
            backgroundMenu
        }
    }

    @ViewBuilder private var backgroundMenu: some View {
        if let add = actions.addApps { Button(L("Add Apps…")) { add() } }
        if let edit = actions.edit { Button(L("Edit Launcher…")) { edit() } }
        if let removeWidget = actions.removeWidget { Button(L("Remove Widget")) { removeWidget() } }
    }
}

/// Drops and the background menu, only on the desktop: pictures (ImageRenderer) can't draw them.
struct LiveLauncherModifiers: ViewModifier {
    let geometry: LauncherGeometry
    let count: Int
    @Binding var index: Int?
    let actions: LauncherActions
    let menu: AnyView

    func body(content: Content) -> some View {
        if actions.isLive {
            content
                .contentShape(Rectangle())
                .onDrop(of: [.fileURL], delegate: LauncherDropDelegate(geometry: geometry, count: count, index: $index, insert: actions.insert))
                .contextMenu { menu }
        } else {
            content
        }
    }
}

/// One icon with its name. Hover shows a soft highlight, pressing shrinks the icon a little.
struct LauncherCell: View {
    let app: String
    let cell: LauncherGeometry.Cell
    let set: LauncherSet
    let look: LauncherLook
    let theme: WidgetTheme
    let fontSize: CGFloat
    let hovered: Bool
    @Environment(\.launcherActions) private var actions
    @Environment(\.launcherIcons) private var icons
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let name = LauncherApps.name(app)
        Button { actions.open(app) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(16, cell.frame.width * 0.2), style: .continuous)
                    .fill(.white.opacity(hovered ? (look == .glass ? 0.16 : 0.2) : 0))
                    .overlay(RoundedRectangle(cornerRadius: min(16, cell.frame.width * 0.2), style: .continuous)
                        .strokeBorder(.white.opacity(hovered && look == .iconsOnly ? 0.35 : 0), lineWidth: 1))
                    .frame(width: cell.frame.width - 2, height: cell.frame.height - 2)
                    .offset(x: 1, y: 1)
                LauncherIcon(app: app, size: cell.icon.width, scale: max(2, displayScale), icons: icons, shadow: look == .iconsOnly)
                    .offset(x: cell.icon.minX - cell.frame.minX, y: cell.icon.minY - cell.frame.minY)
                if let label = cell.label {
                    Text(name)
                        .font(.system(size: fontSize, weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .lineLimit(1).truncationMode(.middle)
                        .modifier(LegibleShadow(on: look == .iconsOnly))
                        .frame(width: label.width, height: label.height)
                        .offset(x: label.minX - cell.frame.minX, y: label.minY - cell.frame.minY)
                }
            }
            .frame(width: cell.frame.width, height: cell.frame.height, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(LauncherPressStyle())
        .help(name)
        .accessibilityLabel(name)
    }
}

/// An app icon at a size, from the environment's icon source.
struct LauncherIcon: View {
    let app: String
    let size: CGFloat
    let scale: CGFloat
    let icons: LauncherIconSource
    var shadow = false

    var body: some View {
        Group {
            if let img = icons.image(app, Int(size * scale)) {
                Image(decorative: img, scale: 1).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(.white.opacity(0.15))
                    .overlay(Image(systemName: "questionmark.app.dashed").font(.system(size: size * 0.4)))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(shadow ? 0.28 : 0.18), radius: shadow ? 4 : 3, y: shadow ? 2 : 1.5)
    }
}

struct LauncherPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Keeps white text readable on any wallpaper without a panel: a tight dark shadow plus a soft one.
struct LegibleShadow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.shadow(color: .black.opacity(0.65), radius: 1, y: 0.5).shadow(color: .black.opacity(0.35), radius: 4, y: 1)
        } else {
            content
        }
    }
}

/// Accepts .app bundles dragged from Finder or the Dock and shows where they will go.
struct LauncherDropDelegate: DropDelegate {
    let geometry: LauncherGeometry
    let count: Int
    @Binding var index: Int?
    let insert: (@MainActor ([String], Int?) -> Void)?

    func validateDrop(info: DropInfo) -> Bool { insert != nil && info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { index = geometry.insertionIndex(at: info.location, appCount: count) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        index = geometry.insertionIndex(at: info.location, appCount: count)
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { index = nil }

    func performDrop(info: DropInfo) -> Bool {
        guard let insert else { return false }
        let at = geometry.insertionIndex(at: info.location, appCount: count)
        index = nil
        let providers = info.itemProviders(for: [.fileURL])
        Task { @MainActor in
            let urls = await LauncherDropDelegate.urls(from: providers)
            let apps = urls.map(\.path).filter(LauncherApps.isApp)
            if !apps.isEmpty { insert(apps, at) }
        }
        return true
    }

    static func urls(from providers: [NSItemProvider]) async -> [URL] {
        var out: [URL] = []
        for p in providers {
            let url: URL? = await withCheckedContinuation { cont in
                _ = p.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
            }
            if let url { out.append(url.standardizedFileURL) }
        }
        return out
    }
}
