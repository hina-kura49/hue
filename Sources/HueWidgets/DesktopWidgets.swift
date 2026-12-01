import SwiftUI
import AppKit
import HueCore

// MARK: - Per-instance runtime

/// Loads one widget instance's data on its refresh interval.
@MainActor
public final class WidgetRuntime: ObservableObject {
    @Published public private(set) var value: (any Sendable)?
    @Published public private(set) var error: String?
    private var task: Task<Void, Never>?

    public init() {}

    public func start(_ module: AnyHueWidget, context: @escaping @MainActor () -> WidgetContext) {
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                let ctx = context()
                do {
                    // Demo mode (screenshots): sample data instead of personal data, when the module has it.
                    let sample = ctx.isSample ? module.sample(ctx) : nil
                    let v: any Sendable
                    if let sample { v = sample } else { v = try await module.load(ctx) }
                    self?.value = v; self?.error = nil
                } catch is CancellationError {
                    return
                } catch {
                    self?.error = error.localizedDescription
                }
                let wait = module.refreshInterval(ctx)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    public func stop() { task?.cancel(); task = nil }
}

/// A widget on its glass panel, at its size.
public struct WidgetHostView: View {
    let module: AnyHueWidget
    let context: WidgetContext
    @ObservedObject var runtime: WidgetRuntime
    var editing = false

    public init(module: AnyHueWidget, context: WidgetContext, runtime: WidgetRuntime, editing: Bool = false) {
        self.module = module; self.context = context; self.runtime = runtime; self.editing = editing
    }

    public var body: some View {
        WidgetPanel(module: module, context: context, value: runtime.value, error: runtime.error)
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4])).foregroundStyle(.white.opacity(0.9))
                        .overlay(alignment: .top) {
                            GlassPill(module.name, symbol: "arrow.up.and.down.and.arrow.left.and.right", selected: true).padding(6)
                        }
                }
            }
    }
}

/// The panel + content for a given value (shared by the live window and screenshots).
public struct WidgetPanel: View {
    let module: AnyHueWidget
    let context: WidgetContext
    let value: (any Sendable)?
    let error: String?

    public init(module: AnyHueWidget, context: WidgetContext, value: (any Sendable)?, error: String? = nil) {
        self.module = module; self.context = context; self.value = value; self.error = error
    }

    public var body: some View {
        let size = context.size.points()
        let bg = context.instance.background.flatMap { CustomImageStore.shared.image(named: $0) }.map { NSImage(cgImage: $0) }
        GlassPanel(theme: context.theme, background: bg) {
            if value == nil, let error {
                WidgetMessage(symbol: "exclamationmark.triangle", text: error, theme: context.theme)
            } else {
                module.body(value, ctx: context)
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Desktop windows

/// A borderless, non-activating panel that lives on the desktop on every Space.
final class WidgetWindow: NSPanel {
    var onDragEnd: ((NSPoint) -> Void)?
    var dragOverlay: DragOverlay?

    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Transparent view on top of a widget in edit mode: drags the window and reports where it was dropped.
final class DragOverlay: NSView {
    weak var window_: WidgetWindow?
    private var start: NSPoint = .zero
    private var origin: NSPoint = .zero
    override func hitTest(_ point: NSPoint) -> NSView? { isHidden ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation; origin = window?.frame.origin ?? .zero
        NSCursor.closedHand.push()
    }
    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        window?.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
    }
    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        if let w = window as? WidgetWindow { w.onDragEnd?(w.frame.origin) }
    }
}

public extension NSScreen {
    /// Stable identifier for saving positions per display.
    var displayKey: String {
        guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(n.uint32Value)?.takeRetainedValue(),
              let s = CFUUIDCreateString(nil, uuid) as String? else { return "main" }
        return s
    }
}

/// Owns the desktop widget windows and the saved board.
@MainActor
public final class DesktopWidgetManager: ObservableObject {
    @Published public private(set) var board: WidgetBoard
    @Published public var editing = false { didSet { refreshWindows() } }
    @Published public var lastMessage: String?
    /// Screenshot/demo mode: widgets show sample data and no permissions are requested.
    public var demoMode = false

    public let registry: WidgetRegistry
    let store: WidgetBoardStore
    private var windows: [UUID: WidgetWindow] = [:]
    var runtimes: [UUID: WidgetRuntime] = [:]
    var lockScreenExport: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    public init(registry: WidgetRegistry = .builtIn, store: WidgetBoardStore = WidgetBoardStore()) {
        self.registry = registry
        self.store = store
        board = store.load()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshWindows() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .hueActiveThemeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.themeChanged() }
        })
    }

    public var hasVisibleWidgets: Bool { board.visible && !board.widgets.isEmpty }

    public func context(for instance: WidgetInstance, sample: Bool = false) -> WidgetContext {
        WidgetContext(instance: instance, theme: WidgetTheme.named(instance.themeOverride ?? WidgetTheme.activeID),
                      fields: registry.widget(instance.kind)?.fields ?? [], commands: board.commands, isSample: sample || demoMode)
    }

    // MARK: Editing the board

    func save() {
        do { try store.save(board) } catch { lastMessage = L("Couldn't save widgets: \(error.localizedDescription)") }
        lockScreenChanged()
    }

    /// Adds a widget of `kind`. Permissions (e.g. Calendar) are requested here, not before.
    @discardableResult
    public func add(_ kind: String) async -> WidgetInstance? {
        guard var inst = registry.makeInstance(kind), let module = registry.widget(kind) else { return nil }
        if let screen = NSScreen.main {
            inst.display = screen.displayKey
            inst.placements[screen.displayKey] = freeSlot(for: inst, on: screen)
        }
        board.widgets.append(inst)
        save()
        refreshWindows()
        if !demoMode, let problem = await module.prepare(context(for: inst)) { lastMessage = problem }
        restart(inst.id)
        return inst
    }

    public func remove(_ id: UUID) {
        board.widgets.removeAll { $0.id == id }
        save()
        refreshWindows()
    }

    public func removeAll() {
        board.widgets.removeAll()
        save()
        refreshWindows()
    }

    public func update(_ inst: WidgetInstance) {
        guard let i = board.widgets.firstIndex(where: { $0.id == inst.id }) else { return }
        board.widgets[i] = inst
        save()
        refreshWindows()
        restart(inst.id)
    }

    public func setVisible(_ on: Bool) { board.visible = on; save(); refreshWindows() }
    public func setClickThrough(_ on: Bool) { board.clickThrough = on; save(); refreshWindows() }
    public func setGrid(_ g: Double) { board.grid = g; save() }
    public func setSaver(_ s: SaverSettings) { board.saver = s; save() }

    public func addCommand(_ spec: CommandWidgetSpec) {
        board.commands.removeAll { $0.id == spec.id }
        board.commands.append(spec)
        save(); restartAll()
    }
    public func approveCommand(_ id: String) {
        guard let i = board.commands.firstIndex(where: { $0.id == id }) else { return }
        board.commands[i].approved = board.commands[i].fingerprint
        save(); restartAll()
    }
    public func removeCommand(_ id: String) {
        board.commands.removeAll { $0.id == id }
        save(); restartAll()
    }

    /// The active Hue theme changed (a theme was applied to icons): restyle every widget.
    public func themeChanged() { objectWillChange.send(); refreshWindows() }

    // MARK: Windows

    private func freeSlot(for inst: WidgetInstance, on screen: NSScreen) -> WidgetPlacement {
        let key = screen.displayKey
        let taken = board.widgets.compactMap { w -> CGRect? in
            guard w.id != inst.id, let p = w.placements[key] else { return nil }
            let s = w.size.points()
            return CGRect(x: p.x, y: p.y, width: s.width, height: s.height)
        }
        return WidgetLayout.firstFree(size: inst.size.points(), taken: taken, in: screen.visibleFrame.size, grid: board.grid)
    }

    private func screen(for inst: WidgetInstance) -> NSScreen? {
        NSScreen.screens.first { $0.displayKey == inst.display } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func frame(for inst: WidgetInstance, on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame
        let size = inst.size.points()
        var p = inst.placements[screen.displayKey] ?? freeSlot(for: inst, on: screen)
        p = WidgetLayout.snap(p, size: size, grid: 1, in: vf.size)  // keep on screen after resolution changes
        return NSRect(x: vf.minX + p.x, y: vf.maxY - p.y - size.height, width: size.width, height: size.height)
    }

    private var desktopLevel: NSWindow.Level {
        board.clickThrough ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    /// Creates, updates or closes windows to match the board.
    public func refreshWindows() {
        let wanted = board.visible ? board.widgets : []
        for (id, w) in windows where !wanted.contains(where: { $0.id == id }) {
            w.orderOut(nil); w.close(); windows[id] = nil
            runtimes[id]?.stop(); runtimes[id] = nil
        }
        for inst in wanted {
            guard let module = registry.widget(inst.kind), let screen = screen(for: inst) else { continue }
            let runtime = runtimes[inst.id] ?? {
                let r = WidgetRuntime()
                runtimes[inst.id] = r
                let id = inst.id
                r.start(module) { [weak self] in
                    let current = self?.board.widgets.first { $0.id == id } ?? inst
                    return self?.context(for: current) ?? WidgetContext(instance: current, theme: .named(nil), fields: module.fields)
                }
                return r
            }()
            let window = windows[inst.id] ?? WidgetWindow(size: inst.size.points())
            windows[inst.id] = window
            let host = NSHostingView(rootView: WidgetHostView(module: module, context: context(for: inst), runtime: runtime, editing: editing))
            host.frame = NSRect(origin: .zero, size: inst.size.points())
            host.safeAreaRegions = []  // borderless window: no title bar inset
            host.sizingOptions = []    // the widget size is fixed; never let content grow the view
            let container = NSView(frame: host.frame)
            container.addSubview(host)
            let overlay = DragOverlay(frame: host.frame)
            overlay.isHidden = !editing
            container.addSubview(overlay)
            window.contentView = container
            window.setFrame(frame(for: inst, on: screen), display: true)
            window.level = editing ? .floating : desktopLevel
            window.ignoresMouseEvents = !editing && board.clickThrough
            let id = inst.id
            window.onDragEnd = { [weak self] origin in self?.dropped(id, at: origin) }
            window.orderFrontRegardless()
        }
    }

    /// Snaps a dragged widget to the grid on the display it was dropped on and saves the position.
    private func dropped(_ id: UUID, at origin: NSPoint) {
        guard let i = board.widgets.firstIndex(where: { $0.id == id }) else { return }
        let size = board.widgets[i].size.points()
        let center = NSPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return }
        let vf = screen.visibleFrame
        let raw = WidgetPlacement(x: origin.x - vf.minX, y: vf.maxY - (origin.y + size.height))
        let p = WidgetLayout.snap(raw, size: size, grid: board.grid, in: vf.size)
        board.widgets[i].placements[screen.displayKey] = p
        board.widgets[i].display = screen.displayKey
        save()
        windows[id]?.setFrame(NSRect(x: vf.minX + p.x, y: vf.maxY - p.y - size.height, width: size.width, height: size.height), display: true)
    }

    private func restart(_ id: UUID) {
        runtimes[id]?.stop(); runtimes[id] = nil
        refreshWindows()
    }

    private func restartAll() {
        for (_, r) in runtimes { r.stop() }
        runtimes.removeAll()
        refreshWindows()
    }

    /// Closes all windows (e.g. when Hue quits).
    public func closeAll() {
        for (_, w) in windows { w.orderOut(nil); w.close() }
        windows.removeAll()
        for (_, r) in runtimes { r.stop() }
        runtimes.removeAll()
    }

    /// Window numbers and frames of the widget windows (for the screenshot helper).
    public var windowFrames: [(number: Int, frame: NSRect)] { windows.values.map { ($0.windowNumber, $0.frame) } }
}

public extension Notification.Name {
    /// Posted by the app when the user picks a Hue theme; widgets restyle to match.
    static let hueActiveThemeChanged = Notification.Name("HueActiveThemeChanged")
}
