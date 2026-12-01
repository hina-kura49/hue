import SwiftUI
import AppKit
import HueCore

/// Applies and restores the Home Screen: renders the picture for each display, sets it as the desktop picture,
/// keeps the "link layer" (small transparent windows over the drawn icons) open, and changes or restores the
/// Finder desktop and the Dock.
@MainActor
public final class HomeScreenManager: ObservableObject {
    @Published public var layout: HomeScreenLayout
    @Published public private(set) var state: HomeScreenState
    @Published public var lastMessage: String?

    public let store: HomeScreenStore
    let runner: SystemCommandRunner
    /// HUE_HOME_DRY_RUN=1: render and record, but never touch the desktop picture, Finder or the Dock.
    public let dryRun: Bool
    private var windows: [NSWindow] = []
    private var observer: NSObjectProtocol?

    public init(store: HomeScreenStore = HomeScreenStore(), runner: SystemCommandRunner? = nil) {
        self.store = store
        dryRun = ProcessInfo.processInfo.environment["HUE_HOME_DRY_RUN"] != nil
        self.runner = runner ?? (dryRun ? RecordingCommandRunner() : ProcessCommandRunner())
        layout = store.loadLayout() ?? HomeScreenLayout.preset(.grid, apps: [])
        state = store.loadState()
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    public var isActive: Bool { state.active }

    public func saveLayout() {
        do { try store.saveLayout(layout) } catch { lastMessage = L("Couldn't save the Home Screen: \(error.localizedDescription)") }
    }

    /// The display's size in pixels and its scale.
    public static func pixels(of screen: NSScreen) -> (width: Int, height: Int, scale: Double) {
        let s = Double(screen.backingScaleFactor)
        return (Int((screen.frame.width * s).rounded()), Int((screen.frame.height * s).rounded()), s)
    }

    // MARK: Apply / Restore

    /// Renders and sets the picture on every display, then updates the desktop files, the Dock and the links.
    public func apply() {
        saveLayout()
        var st = state
        do {
            for screen in NSScreen.screens {
                let key = screen.displayKey
                let (w, h, scale) = Self.pixels(of: screen)
                let result = HomeScreenRenderer.render(layout, width: w, height: h, scale: scale,
                                                       options: HomeScreenRenderer.Options(liveText: false))
                let url = try store.newPictureURL(display: key)
                try writePNG(result.image, to: url)
                if st.originals[key] == nil, let current = NSWorkspace.shared.desktopImageURL(for: screen) {
                    st.originals[key] = Self.original(url: current, options: NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:])
                }
                if !dryRun {
                    // Exactly the display's pixel size, so "fill" maps the picture 1:1 onto the screen.
                    try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                        .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true,
                    ])
                }
                st.rendered[key] = url.path
            }
            if layout.hideDesktopFiles, st.desktopFiles == nil {
                st.desktopFiles = try DesktopFiles.hide(runner: runner)
            } else if !layout.hideDesktopFiles, let previous = st.desktopFiles {
                try DesktopFiles.restore(previous, runner: runner)
                st.desktopFiles = nil
            }
            let dock = store.dock
            if st.dockChanged { try dock.restore(runner: runner); st.dockChanged = false }
            if layout.dock.mode != .keep {
                try dock.apply(layout.dock, runner: runner)
                st.dockChanged = true
            }
            st.active = true
            lastMessage = L("Home Screen applied")
        } catch {
            lastMessage = L("Couldn't apply the Home Screen: \(error.localizedDescription)")
        }
        state = st
        try? store.saveState(st)
        store.removePictures(except: Set(st.rendered.values))
        refreshLinks()
    }

    /// Puts back each display's previous picture, the desktop files and the Dock, and closes the links.
    public func restore() {
        var st = state
        var problems: [String] = []
        for screen in NSScreen.screens {
            guard let original = st.originals[screen.displayKey] else { continue }
            if !dryRun {
                do { try NSWorkspace.shared.setDesktopImageURL(URL(string: original.url) ?? URL(fileURLWithPath: original.url),
                                                                for: screen, options: Self.options(original)) }
                catch { problems.append(error.localizedDescription); continue }
            }
            st.originals[screen.displayKey] = nil
        }
        if let previous = st.desktopFiles {
            do { try DesktopFiles.restore(previous, runner: runner); st.desktopFiles = nil } catch { problems.append(error.localizedDescription) }
        }
        if st.dockChanged {
            do { try store.dock.restore(runner: runner); st.dockChanged = false } catch { problems.append(error.localizedDescription) }
        }
        st.active = false
        // Pictures of displays that are not connected now stay until they come back.
        if st.originals.isEmpty { st.rendered = [:] }
        state = st
        try? store.saveState(st)
        store.removePictures(except: Set(st.rendered.values))
        closeLinks()
        lastMessage = problems.isEmpty ? L("Restored your desktop") : L("Restored, with problems: \(problems.joined(separator: "; "))")
    }

    static func original(url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any]) -> WallpaperOriginal {
        var o = WallpaperOriginal(url: url.absoluteString)
        o.scaling = (options[.imageScaling] as? NSNumber)?.intValue
        o.allowClipping = (options[.allowClipping] as? NSNumber)?.boolValue
        if let c = (options[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) {
            o.fillColor = RGBA(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
        }
        return o
    }

    static func options(_ o: WallpaperOriginal) -> [NSWorkspace.DesktopImageOptionKey: Any] {
        var d: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        if let s = o.scaling { d[.imageScaling] = s }
        if let c = o.allowClipping { d[.allowClipping] = c }
        if let f = o.fillColor { d[.fillColor] = NSColor(srgbRed: f.r, green: f.g, blue: f.b, alpha: f.a) }
        return d
    }

    // MARK: Link layer

    private func screensChanged() {
        guard state.active else { return }
        // A new or resized display needs its own picture; the links follow.
        let missing = NSScreen.screens.contains { screen in
            let key = screen.displayKey
            guard let path = state.rendered[key], let img = readPNG(at: URL(fileURLWithPath: path)) else { return true }
            let px = Self.pixels(of: screen)
            return img.width != px.width || img.height != px.height
        }
        if missing { apply() } else { refreshLinks() }
    }

    /// Opens one small transparent window over each drawn icon, and a click-through window for each live tile.
    public func refreshLinks() {
        closeLinks()
        guard state.active, !dryRun || ProcessInfo.processInfo.environment["HUE_HOME_LINKS"] != nil else { return }
        for screen in NSScreen.screens {
            let (w, h, scale) = Self.pixels(of: screen)
            let geometry = HomeScreenGeometry(layout: layout, width: w, height: h, scale: scale)
            for icon in geometry.icons {
                let frame = geometry.screenRect(icon.hotspot, screenFrame: screen.frame)
                let iconFrame = geometry.screenRect(icon.icon, screenFrame: screen.frame)
                let window = HotspotWindow(frame: frame)
                let view = HotspotView(frame: NSRect(origin: .zero, size: frame.size), app: icon.app,
                                       iconRect: NSRect(x: iconFrame.minX - frame.minX, y: iconFrame.minY - frame.minY,
                                                        width: iconFrame.width, height: iconFrame.height))
                window.contentView = view
                window.orderFrontRegardless()
                windows.append(window)
            }
            for tile in geometry.tiles {
                let frame = geometry.screenRect(tile.rect, screenFrame: screen.frame)
                let window = HotspotWindow(frame: frame)
                window.ignoresMouseEvents = true
                window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
                let host = NSHostingView(rootView: LiveTileText(tile: tile, scale: scale))
                host.frame = NSRect(origin: .zero, size: frame.size)
                host.safeAreaRegions = []
                host.sizingOptions = []
                window.contentView = host
                window.orderFrontRegardless()
                windows.append(window)
            }
        }
    }

    public func closeLinks() {
        for w in windows { w.orderOut(nil); w.close() }
        windows.removeAll()
    }

    /// Window frames of the link layer (for tests and debugging).
    public var linkFrames: [NSRect] { windows.map(\.frame) }
}

/// A borderless, transparent panel on the desktop (above Finder's icons, below normal windows) on every Space.
final class HotspotWindow: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The invisible clickable area over one icon. Hovering shows a faint glow; clicking opens the app.
final class HotspotView: NSView {
    let app: String
    let iconRect: NSRect
    private var hovering = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    init(frame: NSRect, app: String, iconRect: NSRect) {
        self.app = app; self.iconRect = iconRect
        super.init(frame: frame)
        toolTip = HomeScreenRenderer.appName(app)
        setAccessibilityRole(.button)
        setAccessibilityLabel(HomeScreenRenderer.appName(app))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false; pressed = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app), configuration: NSWorkspace.OpenConfiguration())
    }
    override func accessibilityPerformPress() -> Bool {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app), configuration: NSWorkspace.OpenConfiguration()); return true
    }

    override func draw(_ dirtyRect: NSRect) {
        // A nearly invisible fill: fully transparent pixels would let clicks fall through to the desktop.
        NSColor(white: 1, alpha: 0.01).setFill()
        bounds.fill()
        guard hovering else { return }
        let r = iconRect.insetBy(dx: -iconRect.width * 0.06, dy: -iconRect.height * 0.06)
        let path = NSBezierPath(roundedRect: r, xRadius: r.width * 0.24, yRadius: r.width * 0.24)
        NSColor(white: 1, alpha: pressed ? 0.28 : 0.16).setFill()
        path.fill()
    }
}

/// The live text of a clock or date tile, laid out like HomeScreenRenderer draws it in previews.
struct LiveTileText: View {
    let tile: HomeScreenGeometry.Tile
    let scale: Double

    var body: some View {
        TimelineView(.everyMinute) { context in
            let texts = HomeScreenRenderer.tileTexts(tile.tile.kind, now: context.date, locale: .current)
            let l = HomeScreenRenderer.tileTextLayout(tile)
            let k = 1 / CGFloat(scale)
            Group {
                if l.centered {
                    Text(texts.small).font(.system(size: l.smallSize * k, weight: .semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(texts.big).font(.system(size: l.bigSize * k, weight: .light))
                        Spacer(minLength: 0)
                        Text(texts.small).font(.system(size: l.smallSize * k, weight: .medium)).opacity(0.85)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, l.inset * k).padding(.top, l.inset * k * 0.55).padding(.bottom, l.inset * k * 0.8)
                }
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .shadow(color: .black.opacity(0.25), radius: 3)
        }
    }
}
