import SwiftUI
import AppKit
import HueCore

/// State of the Home overlay shared with its view.
@MainActor
public final class LauncherOverlayModel: ObservableObject {
    @Published public var query = ""
    @Published public var selection = 0
    /// Drives the fade/scale animation.
    @Published public var shown = false
    /// Bumped each time the overlay opens, to focus the search field.
    @Published var focusToken = 0
    public init() {}
}

/// The Home overlay: a full-screen glass layer above all windows with the launcher sets as a big icon grid,
/// a clock and a search field. Opens on the global shortcut; Esc, a click outside the icons or the shortcut
/// again close it; Enter or a click opens the app and closes it.
@MainActor
public final class LauncherOverlay: ObservableObject {
    public let manager: DesktopWidgetManager
    let model = LauncherOverlayModel()
    /// Problems with the saved shortcut (conflicts, registration failure).
    @Published public private(set) var problems: [HotkeyProblem] = []
    private var panel: OverlayPanel?
    private var observers: [NSObjectProtocol] = []
    private var hideWork: DispatchWorkItem?
    private var previousApp: NSRunningApplication?

    public init(manager: DesktopWidgetManager) {
        self.manager = manager
        HotkeyCenter.shared.onPress = { [weak self] in self?.toggle() }
        observers.append(NotificationCenter.default.addObserver(forName: .hueLauncherHotkeyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyHotkey() }
        })
    }

    public var isShown: Bool { panel?.isVisible == true && model.shown }
    public var isRegistered: Bool { HotkeyCenter.shared.registered != nil }

    /// Registers the saved shortcut (or unregisters it when turned off) and checks it against macOS's shortcuts.
    public func applyHotkey() {
        let setting = manager.board.launcherHotkey
        var found = HotkeyCheck.problems(setting.hotkey, system: HotkeyCenter.systemShortcuts())
        if setting.enabled, !found.contains(where: \.isBlocking) {
            if let p = HotkeyCenter.shared.register(setting.hotkey) { found.append(p) }
        } else {
            HotkeyCenter.shared.unregister()
        }
        problems = found
    }

    public func toggle() { isShown ? hide() : show() }

    /// Opens on the display under the pointer.
    public func show() {
        hideWork?.cancel()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrame(screen.frame, display: false)
        model.query = ""
        model.selection = 0
        panel.alphaValue = 1
        // Typing needs Hue to be the active app (a non-activating panel loses key status to the app in front).
        // Remember that app to give it back the focus when the overlay closes without launching anything.
        if !NSApp.isActive {
            previousApp = NSWorkspace.shared.frontmostApplication
            NSApp.activate(ignoringOtherApps: true)
        }
        panel.makeKeyAndOrderFront(nil)
        model.focusToken += 1
        // App names are typed in Latin letters: switch the search field to a Roman input source (macOS puts the
        // previous one back when the field loses focus), so "ob" isn't turned into "おb" by a Japanese IME.
        // Activation finishes asynchronously and gives the key back to Hue's last key window: take it again.
        for delay in [0.05, 0.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak panel] in
                guard let self, let panel, panel.isVisible, self.model.shown else { return }
                if !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil); self.model.focusToken += 1 }
                (panel.firstResponder as? NSTextView)?.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
            }
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) { model.shown = true }
    }

    public func hide() { hide(restoreFocus: true) }

    func hide(restoreFocus: Bool) {
        guard let panel, panel.isVisible else { return }
        let previous = previousApp
        previousApp = nil
        if restoreFocus, let previous, !previous.isTerminated { previous.activate() }
        withAnimation(.easeIn(duration: 0.14)) { model.shown = false }
        let work = DispatchWorkItem { [weak panel] in panel?.orderOut(nil) }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    func launch(_ path: String) {
        LauncherActions.launch(path)
        hide(restoreFocus: false)
    }

    private func makePanel() -> OverlayPanel {
        let panel = OverlayPanel()
        panel.onCancel = { [weak self] in self?.hide() }
        let root = LauncherOverlayRoot(model: model, manager: manager, launch: { [weak self] in self?.launch($0) },
                                       dismiss: { [weak self] in self?.hide() })
        let host = NSHostingView(rootView: root)
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })
        return panel
    }
}

/// Borderless full-screen panel above everything, on every Space (also over full-screen apps). It becomes key
/// for typing without activating Hue, so the app you were in stays in front.
final class OverlayPanel: NSPanel {
    var onCancel: (() -> Void)?
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Reads the sets from the manager so the overlay always shows the current launchers.
struct LauncherOverlayRoot: View {
    @ObservedObject var model: LauncherOverlayModel
    @ObservedObject var manager: DesktopWidgetManager
    let launch: (String) -> Void
    let dismiss: () -> Void

    var body: some View {
        LauncherOverlayView(model: model, sets: manager.board.launchers, theme: WidgetTheme.named(WidgetTheme.activeID),
                            launch: launch, dismiss: dismiss)
    }
}

/// The overlay's content. With a backdrop image and `live == false` it renders into a picture (previews).
public struct LauncherOverlayView: View {
    @ObservedObject var model: LauncherOverlayModel
    let sets: [LauncherSet]
    let theme: WidgetTheme
    var live = true
    var now: Date?
    let launch: (String) -> Void
    let dismiss: () -> Void
    @Environment(\.widgetBackdrop) private var backdrop
    @FocusState private var searchFocused: Bool

    public init(model: LauncherOverlayModel, sets: [LauncherSet], theme: WidgetTheme, live: Bool = true, now: Date? = nil,
                launch: @escaping (String) -> Void = { _ in }, dismiss: @escaping () -> Void = {}) {
        self.model = model; self.sets = sets; self.theme = theme; self.live = live; self.now = now
        self.launch = launch; self.dismiss = dismiss
    }

    static let iconSize: CGFloat = 80
    static let cellWidth: CGFloat = 124

    /// Every app once, with the text to search, in set order: the shown name plus the bundle's file name, so a
    /// localized name (システム設定) is also found by its English one (System Settings).
    var allApps: [(path: String, name: String)] {
        var seen = Set<String>()
        return sets.flatMap(\.apps).filter { seen.insert($0).inserted }.map { path in
            let shown = LauncherApps.name(path)
            let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            return (path, shown == file ? shown : shown + " / " + file)
        }
    }

    var results: [String] { LauncherSearch.filter(allApps, query: model.query) }
    var filtering: Bool { !model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    public var body: some View {
        ZStack {
            background
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }
            VStack(spacing: 26) {
                header
                searchField
                content
            }
            .padding(.top, 84)
            .padding(.horizontal, 60)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .scaleEffect(model.shown ? 1 : 0.96)
        }
        .opacity(model.shown ? 1 : 0)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .onChange(of: model.focusToken) { searchFocused = true }
        .onChange(of: model.query) { model.selection = 0 }
        .onAppear { searchFocused = true }
    }

    @ViewBuilder private var background: some View {
        switch backdrop {
        case .live:
            ZStack {
                VisualEffectBlur(material: .fullScreenUI)
                Color.black.opacity(0.28)
            }
        case .image(let img):
            ZStack {
                Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                Color.black.opacity(0.28)
            }
        }
    }

    private var header: some View {
        TimelineView(.everyMinute) { ctx in
            let date = now ?? ctx.date
            VStack(spacing: 2) {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 64, weight: .thin, design: .rounded)).monospacedDigit()
                Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size: 17, weight: .medium)).opacity(0.8)
            }
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        }
        .allowsHitTesting(false)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).opacity(0.75)
            if live {
                TextField("", text: $model.query, prompt: Text(L("Search apps")).foregroundStyle(.white.opacity(0.55)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 19))
                    .focused($searchFocused)
                    .onSubmit { openSelection() }
                    .onKeyPress(.downArrow) { moveSelection(1) }
                    .onKeyPress(.rightArrow) { moveSelection(1) }
                    .onKeyPress(.upArrow) { moveSelection(-1) }
                    .onKeyPress(.leftArrow) { moveSelection(-1) }
                    .onExitCommand { dismiss() }
            } else {
                // Pictures can't draw a real text field: draw its text and caret.
                HStack(spacing: 1) {
                    let caret = Rectangle().frame(width: 2, height: 22).foregroundStyle(theme.accent.color)
                    if model.query.isEmpty {
                        caret
                        Text(L("Search apps")).opacity(0.55)
                    } else {
                        Text(model.query)
                        caret
                    }
                }
                .font(.system(size: 19))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(width: 520)
        .background(Capsule().fill(.white.opacity(0.14)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 1))
    }

    @ViewBuilder private var content: some View {
        if sets.allSatisfy({ $0.apps.isEmpty }) {
            Text(L("No launchers yet. Add some in Hue › Launcher."))
                .font(.title3).opacity(0.8).padding(.top, 40)
        } else if filtering {
            let found = results
            if found.isEmpty {
                Text(L("No apps match “\(model.query)”")).font(.title3).opacity(0.75).padding(.top, 40)
            } else {
                grid(found, selected: min(model.selection, found.count - 1))
            }
        } else {
            // Pictures can't draw scroll views.
            if live {
                ScrollView(.vertical, showsIndicators: false) { setsGrid }
            } else {
                setsGrid
            }
        }
    }

    private var setsGrid: some View {
        VStack(alignment: .leading, spacing: 30) {
            let widest = min(Self.maxColumns, sets.map(\.apps.count).max() ?? 1)
            ForEach(sets.filter { !$0.apps.isEmpty }) { set in
                VStack(alignment: .leading, spacing: 12) {
                    if !set.name.isEmpty {
                        Text(set.name).font(.system(size: 15, weight: .semibold)).opacity(0.85).padding(.leading, 8)
                    }
                    grid(set.apps, selected: nil, columns: widest)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    static let maxColumns = 8

    /// A grid exactly `columns` cells wide (as many as the apps, up to eight), so it centers under the search field.
    private func grid(_ apps: [String], selected: Int?, columns: Int? = nil) -> some View {
        let n = max(1, columns ?? min(Self.maxColumns, apps.count))
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: 0), count: n), alignment: .leading, spacing: 14) {
            ForEach(Array(apps.enumerated()), id: \.offset) { i, app in
                OverlayCell(app: app, selected: selected == i, accent: theme.accent) { launch(app) }
            }
        }
        .fixedSize()
    }

    private func moveSelection(_ d: Int) -> KeyPress.Result {
        guard filtering else { return .ignored }
        let n = results.count
        guard n > 0 else { return .handled }
        model.selection = (min(model.selection, n - 1) + d + n) % n
        return .handled
    }

    private func openSelection() {
        let found = results
        guard filtering, !found.isEmpty else { return }
        launch(found[min(model.selection, found.count - 1)])
    }
}

struct OverlayCell: View {
    let app: String
    let selected: Bool
    let accent: RGBA
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.launcherIcons) private var icons

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                LauncherIcon(app: app, size: LauncherOverlayView.iconSize, scale: 2, icons: icons, shadow: true)
                Text(LauncherApps.name(app))
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            }
            .padding(.vertical, 10).padding(.horizontal, 8)
            .frame(width: LauncherOverlayView.cellWidth - 8)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(selected ? 0.22 : hovered ? 0.14 : 0))
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(accent.color.opacity(0.9), lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(LauncherPressStyle())
        .onHover { hovered = $0 }
        .help(LauncherApps.name(app))
    }
}
