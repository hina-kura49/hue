import SwiftUI
import UniformTypeIdentifiers
import HueCore
import HueWidgets

/// Hue › Home Screen: design an iPhone-style arrangement of app icons, preview it, and make it the desktop picture
/// with clickable icons.
struct HomeScreenView: View {
    @EnvironmentObject var manager: HomeScreenManager
    @State private var preview: CGImage?
    @State private var renderTask: Task<Void, Never>?
    @State private var allApps: [AppEntry] = []
    @State private var confirmApply = false

    private var layout: Binding<HomeScreenLayout> { $manager.layout }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                previewPane
                appsPane
            }
            .frame(minWidth: 460)
            ScrollView { controls.padding(14) }
                .frame(width: 330)
                .glassSurface(cornerRadius: 16)
        }
        .padding(14)
        .safeAreaInset(edge: .bottom) { actionBar.glassSurface(cornerRadius: 16).padding([.horizontal, .bottom], 14) }
        .environment(\.hueAccent, WidgetTheme.named(WidgetTheme.activeID).accent)
        .background(HueWindowBackground(themeID: WidgetTheme.activeID))
        .background(TransparentWindow())
        .onAppear {
            allApps = AppScanner.scan(includeSystem: true)
            if manager.layout.groups.isEmpty || manager.layout.allApps.isEmpty {
                let starters = allApps.prefix(8).map(\.path)
                manager.layout = HomeScreenLayout.preset(.grid, apps: Array(starters), background: manager.layout.background)
            }
            rerender()
        }
        .onChange(of: manager.layout) { _, _ in rerender() }
        .confirmationDialog(L("Change your desktop picture?"), isPresented: $confirmApply) {
            Button(L("Apply Home Screen")) { manager.apply() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(applySummary)
        }
    }

    // MARK: Preview

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Preview")).font(.headline)
                Spacer()
                if manager.isActive {
                    Label(L("On"), systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
            }
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.25))
                if let preview {
                    Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    ProgressView()
                }
            }
            .aspectRatio(screenAspect, contentMode: .fit)
            .accessibilityLabel(L("Preview of your Home Screen"))
        }
        .padding(12)
        .glassSurface(cornerRadius: 16)
    }

    private var screenAspect: CGFloat {
        let f = NSScreen.main?.frame.size ?? CGSize(width: 16, height: 10)
        return f.width / max(1, f.height)
    }

    private func rerender() {
        renderTask?.cancel()
        let layout = manager.layout
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)
        let width = 1200, height = Int((Double(width) * screen.height / screen.width).rounded())
        let scale = Double(width) / screen.width
        renderTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 120_000_000)  // coalesce slider drags
            guard !Task.isCancelled else { return }
            let image = HomeScreenRenderer.render(layout, width: width, height: height, scale: scale).image
            guard !Task.isCancelled else { return }
            await MainActor.run { preview = image }
        }
    }

    // MARK: Apps

    /// The icons of the first block (the main grid). Drag to reorder.
    private var appsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Apps")).font(.headline)
                Text(L("Drag to reorder")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                addMenu(L("Add App"), help: L("Put an app on the Home Screen")) { path in
                    guard !manager.layout.groups.isEmpty else { return }
                    manager.layout.groups[0].apps.append(path)
                }
            }
            List {
                if !manager.layout.groups.isEmpty {
                    ForEach(Array(manager.layout.groups[0].apps.enumerated()), id: \.offset) { i, path in
                        appRow(path) { manager.layout.groups[0].apps.remove(at: i) }
                    }
                    .onMove { manager.layout.groups[0].apps.move(fromOffsets: $0, toOffset: $1) }
                }
            }
            .scrollContentBackground(.hidden)
            .frame(minHeight: 160)
        }
        .padding(12)
        .glassSurface(cornerRadius: 16)
    }

    private func appRow(_ path: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            if path == HomeIconGroup.spacer {
                Image(systemName: "rectangle.dashed").frame(width: 20, height: 20)
                Text(L("Space")).foregroundStyle(.secondary)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                Text(HomeScreenRenderer.appName(path))
            }
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help(L("Remove from the Home Screen"))
                .accessibilityLabel(L("Remove from the Home Screen"))
        }
    }

    private func addMenu(_ title: String, help: String, add: @escaping (String) -> Void) -> some View {
        Menu {
            Button(L("Space")) { add(HomeIconGroup.spacer) }
            Divider()
            ForEach(allApps) { app in Button(app.name) { add(app.path) } }
        } label: { Label(title, systemImage: "plus") }
        .menuStyle(.button)
        .buttonStyle(.glassPill(selected: false))
        .fixedSize()
        .help(help)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            section(L("Arrangement")) {
                HStack {
                    ForEach(HomeScreenLayout.Preset.allCases) { p in
                        HueButton(p.label, help: L("Start from this arrangement (your apps stay)")) { applyPreset(p) }
                    }
                }
                LabeledSlider(title: L("Icon size"), value: layout.iconSize, range: 40...128, format: "%.0f pt")
                LabeledSlider(title: L("Spacing"), value: layout.spacingX, range: 8...96, format: "%.0f pt")
                if !manager.layout.groups.isEmpty && !manager.layout.groups[0].dock {
                    Stepper(L("Columns: \(manager.layout.groups[0].columns)"), value: layout.groups[0].columns, in: 1...12)
                    Picker(L("Position"), selection: layout.groups[0].anchor) {
                        ForEach(HomeAnchor.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle(L("Glass panel behind the icons"), isOn: layout.groups[0].panel)
                }
                Toggle(L("App names"), isOn: layout.labels)
                Toggle(L("Clock tile"), isOn: Binding(get: { manager.layout.tiles.contains { $0.kind == .clock } }, set: setClock))
            }
            section(L("Background")) {
                Picker(L("Fill"), selection: layout.background.kind) {
                    Text(L("Photo")).tag(HomeBackground.Kind.photo)
                    Text(L("Color")).tag(HomeBackground.Kind.color)
                    Text(L("Gradient")).tag(HomeBackground.Kind.gradient)
                }
                .pickerStyle(.segmented)
                switch manager.layout.background.kind {
                case .photo:
                    HStack {
                        Text(manager.layout.background.photo.map { ($0 as NSString).lastPathComponent } ?? L("No photo"))
                            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Spacer()
                        HueButton(L("Choose…"), help: L("Pick a picture for the background")) { choosePhoto() }
                    }
                    HueButton(L("Use current wallpaper"), help: L("Start from the picture your desktop shows now")) {
                        if let url = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }) {
                            manager.layout.background.photo = url.path
                        }
                    }
                case .color:
                    ColorPicker(L("Color"), selection: colorBinding(\.color), supportsOpacity: false)
                case .gradient:
                    ColorPicker(L("Top"), selection: colorBinding(\.color), supportsOpacity: false)
                    ColorPicker(L("Bottom"), selection: colorBinding(\.color2), supportsOpacity: false)
                    HueButton(L("Use theme colors"), help: L("Colors from your Hue theme")) {
                        let t = WidgetTheme.named(WidgetTheme.activeID)
                        manager.layout.background.color = t.accent.mixed(with: .black, 0.45)
                        manager.layout.background.color2 = RGBA(hex: "#07080f")
                    }
                }
            }
            section(L("Icons")) {
                Picker(L("Style"), selection: layout.iconStyle) {
                    ForEach([IconStyle.original, .clear, .clearDark, .tinted, .dark, .monochrome]) { Text($0.label).tag($0) }
                }
                Text(L("Only the picture changes. The apps' own icons stay as they are."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            section(L("Desktop")) {
                Toggle(L("Hide desktop files while the Home Screen is on"), isOn: layout.hideDesktopFiles)
                Text(L("Your files stay in the Desktop folder; Finder just doesn't show them. Restore shows them again."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            dockSection
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var dockSection: some View {
        section(L("Dock")) {
            Picker(L("Dock"), selection: layout.dock.mode) {
                ForEach(DockSettings.Mode.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            if manager.layout.dock.mode == .minimal {
                Text(L("Favorites")).font(.subheadline.weight(.semibold))
                ForEach(Array(manager.layout.dock.favorites.enumerated()), id: \.offset) { i, path in
                    appRow(path) { manager.layout.dock.favorites.remove(at: i) }
                }
                addMenu(L("Add Favorite"), help: L("Keep this app in the Dock")) { manager.layout.dock.favorites.append($0) }
                Toggle(L("Show only running apps"), isOn: layout.dock.staticOnly)
                Toggle(L("Hide automatically"), isOn: layout.dock.autoHide)
                Toggle(L("Smaller icons"), isOn: Binding(get: { manager.layout.dock.tileSize != nil },
                                                         set: { manager.layout.dock.tileSize = $0 ? 40 : nil }))
            }
            Text(L("Hue saves your whole Dock setup first, and Restore puts it back exactly. The Dock's own background is drawn by macOS and can't be changed."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            if let m = manager.lastMessage {
                Text(m).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text(L("Hue keeps running while the Home Screen is on, so the icons stay clickable."))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            HueButton(L("Restore"), unavailable: manager.isActive ? nil : L("The Home Screen isn't on."),
                      help: L("Put back your desktop picture, desktop files and Dock")) { manager.restore() }
            HueButton(L("Apply"), kind: .prominent,
                      unavailable: manager.layout.allApps.isEmpty ? L("Add at least one app first.") : nil,
                      help: L("Make this your desktop picture with clickable icons")) { confirmApply = true }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var applySummary: String {
        var parts = [L("Hue sets a new desktop picture on each display and remembers the current one for Restore.")]
        if manager.layout.hideDesktopFiles { parts.append(L("Finder restarts to hide the desktop files.")) }
        if manager.layout.dock.mode != .keep { parts.append(L("The Dock restarts with the new setup.")) }
        return parts.joined(separator: " ")
    }

    // MARK: Helpers

    private func applyPreset(_ p: HomeScreenLayout.Preset) {
        var next = HomeScreenLayout.preset(p, apps: manager.layout.allApps, background: manager.layout.background)
        next.hideDesktopFiles = manager.layout.hideDesktopFiles
        if p != .panel { next.iconStyle = manager.layout.iconStyle }
        manager.layout = next
    }

    private func setClock(_ on: Bool) {
        if on {
            manager.layout.tiles.append(HomeTile(kind: .clock, anchor: .topRight, offsetX: 64, offsetY: 64, width: 360, height: 150))
        } else {
            manager.layout.tiles.removeAll { $0.kind == .clock }
        }
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        manager.layout.background.photo = url.path
    }

    private func colorBinding(_ key: WritableKeyPath<HomeBackground, RGBA>) -> Binding<Color> {
        Binding(get: { manager.layout.background[keyPath: key].swiftUI },
                set: { c in
                    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
                    manager.layout.background[keyPath: key] = RGBA(Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent))
                })
    }
}

/// A slider with its title and value.
private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: String(format: format, value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range).labelsHidden()
        }
    }
}
