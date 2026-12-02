import AppKit
import ImageIO
import HueCore

/// Hue's optional effect layer: one click-through window per display, just above the desktop picture and below
/// the desktop icons and launcher widgets, showing the current desktop picture dimmed, tinted, blurred or
/// frosted. The desktop picture itself and the system settings are never changed; the windows close with Hue.
@MainActor
public final class DesktopFilterLayer {
    private weak var manager: DesktopWidgetManager?
    private var windows: [String: NSWindow] = [:]
    /// What each window currently shows, to skip work when nothing changed.
    private var shown: [String: String] = [:]
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    init(manager: DesktopWidgetManager) {
        self.manager = manager
    }

    /// Just above the desktop picture; below Finder's icons, widgets that pass clicks share it but come later.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)

    var filter: DesktopFilter? {
        guard let m = manager, m.board.visible, m.board.desktopFilter.isActive else { return nil }
        return m.board.desktopFilter
    }

    /// Opens, updates or closes the windows to match the setting, the displays and their desktop pictures.
    public func refresh() {
        guard let filter else { close(); return }
        startWatching()
        let tint = WidgetTheme.named(WidgetTheme.activeID).accent
        var keep = Set<String>()
        for screen in NSScreen.screens {
            let key = screen.displayKey
            keep.insert(key)
            guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { continue }
            let px = (w: Int(screen.frame.width * screen.backingScaleFactor), h: Int(screen.frame.height * screen.backingScaleFactor))
            let signature = "\(url.path)|\(px.w)x\(px.h)|\(filter)|\(tint)|\(screen.frame)"
            let window = windows[key] ?? Self.makeWindow()
            windows[key] = window
            window.setFrame(screen.frame, display: false)
            if shown[key] != signature {
                guard let image = Self.loadImage(url),
                      let out = DesktopFilterRenderer.render(image, width: px.w, height: px.h, filter: filter, tint: tint) else {
                    window.orderOut(nil); shown[key] = nil; continue
                }
                window.contentView?.layer?.contents = out
                shown[key] = signature
            }
            // Behind every other Hue window on this level (click-through widgets).
            window.orderBack(nil)
        }
        for (key, w) in windows where !keep.contains(key) { w.orderOut(nil); w.close(); windows[key] = nil; shown[key] = nil }
    }

    public func close() {
        for (_, w) in windows { w.orderOut(nil); w.close() }
        windows.removeAll(); shown.removeAll()
        for o in observers { NotificationCenter.default.removeObserver(o); NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observers.removeAll()
        timer?.invalidate(); timer = nil
    }

    /// Window frames (for checks and screenshots).
    public var windowNumbers: [Int] { windows.values.map(\.windowNumber) }

    private func startWatching() {
        guard observers.isEmpty else { return }
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                           object: nil, queue: .main, using: refresh))
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main, using: refresh))
        // macOS posts no public notification when the desktop picture changes: look every few seconds (cheap,
        // the picture is only rendered again when its file or the display changed).
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private static func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.level = level
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.animationBehavior = .none
        let v = NSView()
        v.wantsLayer = true
        v.layer?.contentsGravity = .resizeAspectFill
        w.contentView = v
        return w
    }

    /// The desktop picture (the first image of a dynamic HEIC). Folders of rotating pictures are not supported.
    static func loadImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateImageAtIndex(src, 0, opts as CFDictionary)
    }
}
