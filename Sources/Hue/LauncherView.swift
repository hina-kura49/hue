import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HueCore
import HueWidgets

extension Notification.Name {
    /// A launcher widget asked to edit its set (AppDelegate.pendingLauncherSet).
    static let hueShowLauncherSet = Notification.Name("HueShowLauncherSet")
}

/// Hue › Launcher: launcher sets (name, apps, order, grid), launcher widgets on the desktop, the Home overlay's
/// shortcut and the desktop filter layer.
struct LauncherView: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @EnvironmentObject var overlay: LauncherOverlay
    @State private var pane: Pane?
    @State private var confirmDelete: UUID?

    enum Pane: Hashable { case set(UUID), hotkey, filter }

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                Section(L("Launchers")) {
                    ForEach(manager.board.launchers) { set in
                        Label(set.name.isEmpty ? L("Untitled") : set.name, systemImage: "square.grid.3x3")
                            .badge(set.apps.count)
                            .tag(Pane.set(set.id))
                            .contextMenu { Button(L("Delete Launcher…")) { confirmDelete = set.id } }
                    }
                    .onMove { manager.moveLauncherSets(from: $0, to: $1) }
                    if manager.board.launchers.isEmpty {
                        Text(L("Nothing yet")).foregroundStyle(.secondary).font(.callout)
                    }
                }
                Section(L("Everywhere")) {
                    Label(L("Home overlay"), systemImage: "command").tag(Pane.hotkey)
                    Label(L("Desktop filter"), systemImage: "camera.filters").tag(Pane.filter)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationSplitViewColumnWidth(min: 210, ideal: 240)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    HueButton(kind: .prominent, help: L("Make a new launcher set")) { newSet() } label: {
                        Label(L("New Launcher"), systemImage: "plus")
                    }
                    Spacer()
                    HueButton(unavailable: selectedSetID == nil ? L("Select a launcher in the list first.") : nil,
                              help: L("Delete the selected launcher")) { confirmDelete = selectedSetID } label: {
                        Image(systemName: "minus").accessibilityLabel(L("Delete Launcher…"))
                    }
                }
                .padding(10)
            }
        } detail: {
            Group {
                switch pane {
                case .set(let id) where manager.launcherSet(id) != nil: LauncherSetEditor(setID: id).id(id)
                case .filter: DesktopFilterSettings()
                default: HotkeySettings()
                }
            }
            .scrollContentBackground(.hidden)
        }
        .environment(\.hueAccent, WidgetTheme.named(WidgetTheme.activeID).accent)
        .background(HueWindowBackground(themeID: WidgetTheme.activeID))
        .background(TransparentWindow())
        .onAppear(perform: showPending)
        .onReceive(NotificationCenter.default.publisher(for: .hueShowLauncherSet)) { _ in showPending() }
        .confirmationDialog(L("Delete this launcher?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(L("Delete"), role: .destructive) {
                if let id = confirmDelete { manager.removeLauncherSet(id); if pane == .set(id) { pane = nil } }
                confirmDelete = nil
            }
            Button(L("Cancel"), role: .cancel) { confirmDelete = nil }
        } message: { Text(L("Its widgets are removed from the desktop. The apps themselves are not touched.")) }
    }

    private var selectedSetID: UUID? { if case .set(let id) = pane { id } else { nil } }

    private func showPending() {
        if let id = AppDelegate.pendingLauncherSet { pane = .set(id); AppDelegate.pendingLauncherSet = nil }
        else if pane == nil { pane = manager.board.launchers.first.map { .set($0.id) } ?? .hotkey }
    }

    private func newSet() {
        let n = manager.board.launchers.count
        let set = manager.addLauncherSet(name: n == 0 ? L("Favorites") : L("Launcher \(n + 1)"),
                                         apps: n == 0 ? LauncherApps.starterApps : [])
        pane = .set(set.id)
    }
}

// MARK: - One set

struct LauncherSetEditor: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @EnvironmentObject var overlay: LauncherOverlay
    let setID: UUID
    @State private var name = ""
    @State private var look: LauncherLook = .default
    @State private var picking = false
    @State private var dropTargeted = false

    var set: LauncherSet { manager.launcherSet(setID) ?? LauncherSet(name: "") }

    var body: some View {
        Form {
            Section {
                LauncherPreview(set: set, look: look)
                Picker(L("Look"), selection: $look) {
                    ForEach(LauncherLook.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    HueButton(kind: .prominent, help: L("Put this launcher on your desktop with the look above")) {
                        manager.addLauncherWidget(set: setID, look: look)
                    } label: { Label(L("Add to Desktop"), systemImage: "plus.rectangle.on.rectangle") }
                    HueButton(help: L("Open the Home overlay now")) { overlay.show() } label: {
                        Label(L("Show Home Overlay"), systemImage: "command")
                    }
                }
                HStack {
                    HueButton(unavailable: set.apps.isEmpty ? L("Add apps to this launcher first.") : nil,
                              help: L("Take this launcher off the desktop and put each of its apps there as its own icon, to drag anywhere. The Home overlay still shows them.")) {
                        manager.placeAppsSeparately(setID)
                    } label: { Label(L("Place Apps Separately"), systemImage: "square.grid.3x3.middle.filled") }
                    if !manager.appIconWidgets(from: setID).isEmpty {
                        HueButton(help: L("Put this launcher's separate app icons back together in one launcher widget")) {
                            manager.groupIntoLauncher(setID, look: look)
                        } label: { Label(L("Group into a Launcher"), systemImage: "square.grid.3x3.fill") }
                    }
                }
            }
            Section(L("Name")) {
                TextField(L("Name"), text: $name, prompt: Text(L("e.g. Dev or Media")))
                    .onSubmit(commitName)
                    .onChange(of: name) { commitName() }
            }
            Section {
                if set.apps.isEmpty {
                    Text(L("Drop apps here from Finder or the Dock, or use the buttons below."))
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
                }
                ForEach(Array(set.apps.enumerated()), id: \.element) { i, app in
                    AppRow(app: app, first: i == 0, last: i == set.apps.count - 1,
                           move: { manager.shiftApp(app, in: setID, by: $0) },
                           remove: { manager.removeApp(app, from: setID) })
                }
                .onMove { from, to in
                    var s = set
                    s.apps.move(fromOffsets: from, toOffset: to)
                    manager.updateLauncherSet(s)
                }
                HStack {
                    Button(L("Add Apps…")) { manager.chooseApps(for: setID) }
                    Button(L("Choose from Hue's App List…")) { picking = true }
                }
            } header: {
                Text(L("Apps"))
            } footer: {
                Text(L("Drag to reorder. You can also drop apps on the launcher widget itself."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                Task { @MainActor in
                    let apps = await AppDrop.apps(from: providers)
                    if !apps.isEmpty { manager.insertApps(apps, into: setID) }
                }
                return true
            }
            Section(L("Grid")) {
                Stepper(value: binding(\.columns), in: LauncherSet.columnRange) {
                    LabeledContent(L("Columns"), value: "\(set.columns)")
                }
                Picker(L("Rows"), selection: binding(\.rows)) {
                    Text(L("Fit all apps")).tag(0)
                    ForEach(1...12, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                }
                LabeledContent(L("Icon size")) {
                    Slider(value: binding(\.iconSize), in: LauncherSet.iconSizeRange, step: 4)
                    Text(verbatim: "\(Int(set.iconSize)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                LabeledContent(L("Spacing")) {
                    Slider(value: binding(\.spacing), in: LauncherSet.spacingRange, step: 2)
                    Text(verbatim: "\(Int(set.spacing)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                Toggle(L("App names"), isOn: binding(\.labels))
                Toggle(L("Show the launcher's name"), isOn: binding(\.showTitle))
            }
            let widgets = manager.launcherWidgets(for: setID)
            if !widgets.isEmpty {
                Section {
                    ForEach(widgets) { w in
                        HStack {
                            Picker(L("Look"), selection: Binding(get: { LauncherLook(option: w.options[LauncherLook.optionKey]) },
                                                                 set: { var n = w; n.options[LauncherLook.optionKey] = $0.rawValue; manager.update(n) })) {
                                ForEach(LauncherLook.allCases) { Text($0.label).tag($0) }
                            }
                            Button(L("Remove"), role: .destructive) { manager.remove(w.id) }
                        }
                    }
                } header: {
                    Text(L("On your desktop"))
                } footer: {
                    Text(L("Move widgets in Hue › Widgets with “Move widgets”. Launchers always take clicks, even when other widgets let clicks pass through."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { name = set.name }
        .sheet(isPresented: $picking) { AppPicker(setID: setID) }
    }

    private func commitName() {
        guard name != set.name else { return }
        var s = set; s.name = name; manager.updateLauncherSet(s)
    }

    private func binding<T>(_ key: WritableKeyPath<LauncherSet, T>) -> Binding<T> {
        Binding(get: { set[keyPath: key] }, set: { var s = set; s[keyPath: key] = $0; manager.updateLauncherSet(s) })
    }
}

struct AppRow: View {
    let app: String
    let first: Bool
    let last: Bool
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: app).resolvingSymlinksInPath().path))
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(LauncherApps.name(app))
                if !LauncherApps.isApp(app) {
                    Text(L("Not found")).font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Button { move(-1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.borderless).disabled(first)
                .help(L("Move Earlier"))
            Button { move(1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless).disabled(last)
                .help(L("Move Later"))
            Button(role: .destructive, action: remove) { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                .help(L("Remove from Launcher"))
        }
    }
}

/// The set's widget on the current desktop picture (or a neutral one), as it looks on the desktop.
struct LauncherPreview: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let set: LauncherSet
    let look: LauncherLook
    var height: CGFloat = 250

    var body: some View {
        let item = LauncherComposer.Item(set: set, look: look, origin: .zero)
        let ctx = LauncherComposer.context(for: item, theme: WidgetTheme.named(WidgetTheme.activeID))
        let size = ctx.instance.points
        let k = min(1, (height - 32) / size.height, 560 / size.width)
        ZStack {
            WallpaperBackdrop(filter: manager.board.desktopFilter)
            WidgetPanel(module: AnyHueWidget(LauncherWidget()), context: ctx, value: 0)
                .environment(\.widgetBackdrop, .image(DesktopPicture.blurred(width: 400)))
                .scaleEffect(k)
                .frame(width: size.width * k, height: size.height * k)
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(L("Preview"))
    }
}

/// The current desktop picture with the filter applied, filling the view.
struct WallpaperBackdrop: View {
    let filter: DesktopFilter
    var body: some View {
        let img = DesktopPicture.filtered(filter)
        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
    }
}

/// Small copies of the main display's desktop picture for previews (read only).
@MainActor
enum DesktopPicture {
    private static var cache: [String: CGImage] = [:]

    static var small: CGImage {
        let url = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        let key = "small|\(url?.path ?? "")"
        if let c = cache[key] { return c }
        var img = WidgetComposer.neutralWallpaper(size: CGSize(width: 800, height: 500), scale: 1)
        if let url, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
           let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                     kCGImageSourceThumbnailMaxPixelSize: 1000] as CFDictionary) {
            img = thumb
        }
        cache[key] = img
        return img
    }

    static func filtered(_ filter: DesktopFilter) -> CGImage {
        let base = small
        guard filter.isActive else { return base }
        let key = "f|\(filter)|\(WidgetTheme.activeID)|\(base.width)"
        if let c = cache[key] { return c }
        let out = DesktopFilterRenderer.render(base, width: base.width, height: base.height, filter: filter,
                                               tint: WidgetTheme.named(WidgetTheme.activeID).accent) ?? base
        if cache.count > 40 { cache = cache.filter { $0.key.hasPrefix("small") } }
        cache[key] = out
        return out
    }

    static func blurred(width: Int) -> CGImage {
        filtered(DesktopFilter(effect: .frost, strength: 0.4))
    }
}

/// Pick apps from the list Hue already shows in its main window.
struct AppPicker: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let setID: UUID
    @State private var search = ""
    @State private var chosen: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            TextField(L("Search apps"), text: $search).textFieldStyle(.roundedBorder).padding(12)
            List {
                ForEach(apps, id: \.path) { app in
                    Toggle(isOn: Binding(get: { chosen.contains(app.path) },
                                         set: { on in if on { chosen.append(app.path) } else { chosen.removeAll { $0 == app.path } } })) {
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 22, height: 22)
                            Text(app.name)
                        }
                    }
                }
            }
            HStack {
                Text(L("\(chosen.count) selected")).foregroundStyle(.secondary)
                Spacer()
                Button(L("Cancel"), role: .cancel) { dismiss() }
                Button(L("Add")) { manager.insertApps(chosen, into: setID); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 420, height: 520)
        .onAppear { if model.apps.isEmpty { model.reload() } }
    }

    private var apps: [AppEntry] {
        let inSet = Set(manager.launcherSet(setID)?.apps ?? [])
        let all = model.apps.filter { !inSet.contains($0.path) }
        let found = LauncherSearch.filter(all.map { ($0.path, $0.name) }, query: search)
        let byPath = Dictionary(all.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return found.compactMap { byPath[$0] }
    }
}

enum AppDrop {
    /// .app bundles among dropped files (launcher sets hold apps only).
    static func apps(from providers: [NSItemProvider]) async -> [String] {
        await paths(from: providers).filter(LauncherApps.isApp)
    }

    /// Apps, files and folders among dropped items (single desktop icons).
    static func items(from providers: [NSItemProvider]) async -> [String] {
        DesktopItem.placeable(await paths(from: providers))
    }

    private static func paths(from providers: [NSItemProvider]) async -> [String] {
        var out: [String] = []
        for p in providers {
            let url: URL? = await withCheckedContinuation { cont in
                _ = p.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
            }
            if let path = url?.standardizedFileURL.path { out.append(path) }
        }
        return out
    }
}

// MARK: - Home overlay shortcut

struct HotkeySettings: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @EnvironmentObject var overlay: LauncherOverlay

    var setting: HotkeySetting { manager.board.launcherHotkey }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Home overlay")).font(.title3.bold())
                    Text(L("Press the shortcut anywhere to see all your launchers over a blurred screen. Type to filter, Return opens the first match, Esc closes."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Toggle(L("Open with a keyboard shortcut"), isOn: Binding(get: { setting.enabled }, set: {
                    var s = setting; s.enabled = $0; manager.setLauncherHotkey(s)
                }))
                LabeledContent(L("Shortcut")) {
                    HotkeyRecorder(hotkey: setting.hotkey) { h in var s = setting; s.hotkey = h; manager.setLauncherHotkey(s) }
                }
                ForEach(overlay.problems, id: \.self) { p in
                    Label(p.message, systemImage: p.isBlocking ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(p.isBlocking ? .red : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    if !overlay.problems.isEmpty {
                        let suggestion = HotkeyCheck.suggestion(system: HotkeyCenter.systemShortcuts(), except: setting.hotkey)
                        Button(L("Use \(suggestion.display)")) { var s = setting; s.hotkey = suggestion; manager.setLauncherHotkey(s) }
                    }
                    if setting.hotkey != .defaultHome {
                        Button(L("Reset to \(Hotkey.defaultHome.display)")) {
                            var s = setting; s.hotkey = .defaultHome; manager.setLauncherHotkey(s)
                        }
                    }
                    Spacer()
                    Button(L("Try It")) { overlay.show() }
                }
            } footer: {
                Text(L("The shortcut works while Hue is running and needs no Accessibility permission."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { overlay.applyHotkey() }
    }
}

/// Click, then press the new shortcut. Esc cancels.
struct HotkeyRecorder: View {
    let hotkey: Hotkey
    let set: (Hotkey) -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? L("Type a shortcut…") : hotkey.display)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .frame(minWidth: 120)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .accentColor : nil)
        .help(L("Click, then press the keys you want. Esc cancels."))
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty { stop(); return nil }
            let mods = Hotkey.Modifiers(cocoa: event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
            set(Hotkey(keyCode: UInt32(event.keyCode), modifiers: mods))
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: - Desktop filter

struct DesktopFilterSettings: View {
    @EnvironmentObject var manager: DesktopWidgetManager

    var filter: DesktopFilter { manager.board.desktopFilter }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Desktop filter")).font(.title3.bold())
                    Text(L("A layer just above your desktop picture that dims, tints, blurs or frosts it, so launcher icons stand out. Your desktop picture and settings are never changed; the layer goes away when Hue quits."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ZStack {
                    WallpaperBackdrop(filter: filter)
                    if let set = manager.board.launchers.first(where: { !$0.apps.isEmpty }) {
                        let item = LauncherComposer.Item(set: set, look: .iconsOnly, origin: .zero)
                        let ctx = LauncherComposer.context(for: item, theme: WidgetTheme.named(WidgetTheme.activeID))
                        let size = ctx.instance.points
                        let k = min(1, 200 / size.height, 480 / size.width)
                        WidgetPanel(module: AnyHueWidget(LauncherWidget()), context: ctx, value: 0)
                            .scaleEffect(k).frame(width: size.width * k, height: size.height * k)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 240, maxHeight: 240)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Picker(L("Effect"), selection: Binding(get: { filter.effect }, set: { var f = filter; f.effect = $0; manager.setDesktopFilter(f) })) {
                    ForEach(DesktopFilter.Effect.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(L("Strength")) {
                    Slider(value: Binding(get: { filter.strength }, set: { var f = filter; f.strength = $0; manager.setDesktopFilter(f) }), in: 0...1)
                    Text(verbatim: "\(Int((filter.strength * 100).rounded())) %").monospacedDigit().frame(width: 48, alignment: .trailing)
                }
                .disabled(!filter.isActive)
                if filter.effect == .tint {
                    Toggle(L("Use the Hue theme's color"), isOn: Binding(get: { filter.tint == nil }, set: {
                        var f = filter; f.tint = $0 ? nil : WidgetTheme.named(WidgetTheme.activeID).accent; manager.setDesktopFilter(f)
                    }))
                    if let tint = filter.tint {
                        ColorPicker(L("Tint color"), selection: Binding(get: { tint.swiftUI }, set: { c in
                            guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
                            var f = filter; f.tint = RGBA(Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent)); manager.setDesktopFilter(f)
                        }), supportsOpacity: false)
                    }
                }
            } footer: {
                if !manager.board.visible {
                    Text(L("Desktop widgets are turned off in Hue › Widgets, so the filter is hidden too."))
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }
}
