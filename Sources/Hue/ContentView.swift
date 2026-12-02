import SwiftUI
import UniformTypeIdentifiers
import HueCore
import HueWidgets

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var showInspector = true
    @State private var confirmRestoreAll = false
    @AppStorage("hideGuide") private var hideGuide = false

    private let columns = [GridItem(.adaptive(minimum: 196), spacing: 14)]

    var body: some View {
        VStack(spacing: 0) {
            if !hideGuide { GuideBar(hide: { hideGuide = true }).padding(.horizontal, 16).padding(.top, 10) }
            themeBar
            Divider()
            ScrollView {
                if model.visibleApps.isEmpty && !model.busy {
                    ContentUnavailableView.search(text: model.search).padding(.top, 60)
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(model.visibleApps) { app in
                        AppCard(app: app)
                            .onTapGesture { model.selection = app.path; showInspector = true }
                    }
                }
                .padding(16)
            }
            Divider()
            actionBar
        }
        .inspector(isPresented: $showInspector) {
            InspectorView().inspectorColumnWidth(min: 280, ideal: 300, max: 360)
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: "Search apps")
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    Toggle("Only apps Hue can change", isOn: $model.onlyChangeable)
                    Toggle("Show system apps", isOn: $model.showSystem)
                    Section("What the badges mean") {
                        if !model.helperInstalled {
                            Text("Needs password: macOS asks for your Mac password when you apply")
                        }
                        Text("Needs permission: allow Hue in System Settings › App Management")
                        Text("System: macOS doesn't let any app change its icon")
                        Button("Open App Management settings…") { model.openAppManagementSettings() }
                    }
                } label: {
                    Label("Filter", systemImage: model.onlyChangeable || model.showSystem
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .help("Choose which apps are listed")
                Button { model.activeSheet = .recipes } label: { Label("Recipes", systemImage: "list.bullet.rectangle") }
                    .help("Browse community recipes that tune how app glyphs are separated")
                Menu {
                    Button("Theme from photo…") { model.activeSheet = .photoTheme }
                    Button("Photo mosaic…") { model.activeSheet = .mosaic }
                    Divider()
                    Button("Import photo theme…") { model.importPhotoTheme() }
                } label: { Label("Photo", systemImage: "photo.on.rectangle.angled") }
                .help("Make a theme or a mosaic from one of your photos")
                Button { openWindow(id: "widgets") } label: { Label("Widgets", systemImage: "square.grid.2x2") }
                    .help("Desktop widgets and the lock screen, in the style of your Hue theme")
                Button { openWindow(id: "launcher") } label: { Label(L("Launcher"), systemImage: "square.grid.3x3.fill") }
                    .help(L("App launchers on your desktop and a Home overlay on a shortcut"))
                Menu {
                    Button("Re-apply all") { model.reapplyAll() }
                        .help("Write your saved icons again, for example after app updates")
                    Button("Restart Dock") { model.restartDock() }
                    Divider()
                    Button("Import theme…") { model.importTheme() }
                    Button("Export theme…") { model.exportTheme() }
                    Divider()
                    Button("Browse recipes…") { model.activeSheet = .recipes }
                    Button("Import recipe…") { model.importRecipeFile() }
                    Divider()
                    Button("App Management permission…") { model.showOnboarding = true }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                .help("More actions")
                Button { showInspector.toggle() } label: { Image(systemName: "sidebar.right") }
                    .help(showInspector ? L("Hide the app details") : L("Show the app details"))
            }
        }
        .navigationTitle("Hue")
        .environment(\.hueAccent, WidgetTheme.named(model.activeThemeID).accent)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .background(TransparentWindow())
        .sheet(isPresented: $model.showOnboarding) { OnboardingView().environmentObject(model) }
        .sheet(item: $model.activeSheet) { sheet in
            Group {
                switch sheet {
                case .recipes: RecipeBrowserView()
                case .photoTheme: PhotoThemeSheet()
                case .mosaic: MosaicSheet()
                }
            }
            .environmentObject(model)
        }
        .confirmationDialog("Put back the original icons?", isPresented: $confirmRestoreAll) {
            Button("Restore \(model.appliedPaths.count) app icons", role: .destructive) { model.restoreAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every icon Hue changed goes back to how it was. Your styles stay in the preview, so you can apply them again.")
        }
        .onAppear {
            if model.apps.isEmpty { model.reload() }
            if ProcessInfo.processInfo.environment["HUE_DEMO_WIDGETS_WINDOW"] != nil { openWindow(id: "widgets") }
            AppDelegate.openWindowByID = { [openWindow] id in openWindow(id: id) }
            if ProcessInfo.processInfo.environment["HUE_DEMO_LAUNCHER_WINDOW"] != nil { openWindow(id: "launcher") }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.didBecomeActive()
        }
    }

    /// Step 1: themes. The common themes are pills; Metal sits in "More".
    private var themeBar: some View {
        HStack(spacing: 10) {
            // The scope sits under the title so the pills get the whole row and never run into it.
            VStack(alignment: .leading, spacing: 0) {
                Text("Theme").font(.headline)
                Text(model.included.isEmpty ? LocalizedStringKey("All apps Hue can change")
                     : model.included.count == 1 ? LocalizedStringKey("1 checked app") : LocalizedStringKey("\(model.included.count) checked apps"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help("Check apps to preview a theme on just those apps")
            }
            .fixedSize()
            // Scrolls sideways in narrow windows instead of pushing the layout wider.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Theme.all.filter { $0.id != Theme.metal.id }) { theme in
                        themePill(theme)
                    }
                    Menu {
                        Button(model.previewedThemeID == Theme.metal.id ? "✓ " + Theme.metal.name : Theme.metal.name) { model.applyTheme(Theme.metal) }
                    } label: { Text(model.previewedThemeID == Theme.metal.id ? Theme.metal.name : L("More")) }
                    .menuStyle(.button)
                    .buttonStyle(.glassPill(selected: model.previewedThemeID == Theme.metal.id))
                    .fixedSize()
                    .help("Older styles (Metal)")
                    photoThemeMenu
                    glassMenu
                }
                .padding(.vertical, 3).padding(.horizontal, 2)
            }
            .layoutPriority(-1)
            .clipped()
            // A soft fade at the right edge shows that the row scrolls.
            .mask(HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18) })
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    /// Saved photo themes and "Theme from photo…".
    private var photoThemeMenu: some View {
        let selected = model.previewedThemeID?.hasPrefix("photo:") == true
        let current = model.previewedThemeID.flatMap(PhotoTheme.parseThemeID).flatMap { id in model.photoThemes.first { $0.id == id.id } }
        return Menu {
            ForEach(model.photoThemes) { t in
                Menu(t.name) {
                    ForEach(PhotoTheme.Variant.allCases) { v in
                        Button(model.previewedThemeID == t.themeID(v) ? "✓ \(v.label)" : v.label) { model.applyTheme(t.theme(v)) }
                    }
                }
            }
            if !model.photoThemes.isEmpty { Divider() }
            Button("Theme from photo…") { model.activeSheet = .photoTheme }
            Button("Photo mosaic…") { model.activeSheet = .mosaic }
        } label: { Text(current?.name ?? L("Photo")) }
        .menuStyle(.button)
        .buttonStyle(.glassPill(selected: selected))
        .fixedSize()
        .help("Themes made from your photos")
    }

    /// One click: a glass material on every app Hue can change.
    private var glassMenu: some View {
        let selected = model.previewedThemeID?.hasPrefix("glass-") == true
        let current = model.previewedThemeID.flatMap { $0.hasPrefix("glass-") ? GlassMaterial(rawValue: String($0.dropFirst(6))) : nil }
        return Menu {
            Section("Make everything glass") {
                ForEach(GlassMaterial.allCases) { m in
                    Button(current == m ? "✓ \(m.label)" : m.label) { model.makeEverythingGlass(m) }
                        .help(m.summary)
                }
            }
        } label: { Text(current.map(\.glassName) ?? L("Glass")) }
        .menuStyle(.button)
        .buttonStyle(.glassPill(selected: selected))
        .fixedSize()
        .help("Make everything glass: one material on every app Hue can change (apps whose glass would look poor are left out)")
    }

    private func themePill(_ theme: Theme) -> some View {
        Button(theme.name) { model.applyTheme(theme) }
            .buttonStyle(.glassPill(selected: model.previewedThemeID == theme.id))
            .help("Preview \(theme.name). Nothing changes until you press Apply.")
            .accessibilityHint("Previews the \(theme.name) theme on the checked apps")
    }

    /// Always-visible feedback, the Restore all escape hatch, and the one primary action: Apply.
    private var actionBar: some View {
        let avail = model.applyAvailability
        return HStack(spacing: 10) {
            if model.busy { ProgressView().controlSize(.small) }
            if let f = model.feedback {
                Label(f.message, systemImage: f.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(f.isError ? Color.orange : Color.green)
                    .lineLimit(1)
                if !f.undoPaths.isEmpty {
                    HueButton(L("Undo"), help: L("Put back the original icons of the apps you just changed")) { model.undoLastApply() }
                }
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            if !model.skippedLowQuality.isEmpty {
                HueButton(L("Include \(model.skippedLowQuality.count) anyway"),
                          help: L("These apps' shapes can't be cut out cleanly, so Clear styles may look noisy or faint.")) {
                    model.includeSkipped()
                }
            }
            Spacer(minLength: 8)
            HueButton(L("Restore all…"),
                      unavailable: model.appliedPaths.isEmpty ? L("Nothing to restore: Hue hasn't changed any icons yet.") : nil,
                      help: L("Put back the original icon of every app Hue changed (\(model.appliedPaths.count))")) {
                confirmRestoreAll = true
            }
            Text(avail.isReady ? "" : avail.hint)
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: 220, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
            HueButton(avail.title, kind: .prominent,
                      unavailable: avail == .nothingChecked ? avail.hint : nil, help: avail.hint) {
                switch avail {
                case .ready: model.apply(Array(model.included))
                case .needsAppManagement: model.showOnboarding = true
                case .nothingChecked: break
                }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.busy)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

/// First-run guide: 1 pick a theme → 2 check the previews → 3 Apply. The current step is highlighted.
struct GuideBar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.hueAccent) private var accent
    let hide: () -> Void

    var body: some View {
        let step = model.guideStep
        HStack(spacing: 14) {
            if step >= 4 {
                Label("Done. Your icons are changed. “Restore all” puts the originals back any time.", systemImage: "checkmark.seal.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(.green)
            } else {
                item(1, L("Pick a theme"), L("Click a theme below"), step)
                chevron
                item(2, L("Check the previews"), L("Click an app to fine-tune it"), step)
                chevron
                item(3, L("Apply"), L("Writes the icons. You can undo"), step)
            }
            Spacer(minLength: 0)
            HueButton(step >= 4 ? L("Got it") : L("Hide guide"), help: L("Hide these steps")) { hide() }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassSurface(cornerRadius: 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Getting started")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }

    private func item(_ n: Int, _ title: String, _ detail: String, _ step: Int) -> some View {
        let done = n < step, current = n == step
        return HStack(spacing: 8) {
            ZStack {
                Circle().fill(current ? HueControl.fill(accent) : done ? Color.green : Color.primary.opacity(0.12))
                if done { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) }
                else { Text(verbatim: "\(n)").font(.callout.weight(.bold)).foregroundStyle(current ? .white : .secondary) }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.callout.weight(current ? .bold : .medium)).foregroundStyle(current || done ? .primary : .secondary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? L("Done") : current ? L("Current step") : "")
    }
}

struct AppCard: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(BackdropTile.key) private var backdrop = PreviewSheet.Backdrop.wallpaper.rawValue
    let app: AppEntry

    var body: some View {
        let selected = model.selection == app.path
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                icon(model.before[app.path])
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                icon(model.after[app.path])
                    .opacity(app.access == .system || (app.access == .protected && model.appManagement != .allowed) ? 0.35 : 1)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(BackdropTile(kind: backdrop, cornerRadius: 12))
            HStack(spacing: 4) {
                if app.access.isChangeable {
                    Toggle("", isOn: Binding(get: { model.included.contains(app.path) },
                                             set: { _ in model.toggleIncluded(app.path) }))
                        .toggleStyle(.checkbox).labelsHidden()
                }
                Text(app.name).font(.callout).lineLimit(1)
            }
            badges
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .glassSurface(cornerRadius: 18, highlighted: selected || dropTargeted)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .onDrop(of: [.fileURL], isTargeted: app.access.isChangeable ? $dropTargeted : .constant(false)) { providers in
            guard app.access.isChangeable else { return false }
            return loadDroppedImage(providers) { model.importImage($0, for: app.path) }
        }
    }
    @State private var dropTargeted = false

    @ViewBuilder private var badges: some View {
        HStack(spacing: 4) {
            switch app.access {
            case .writable: EmptyView()
            case .system: InfoBadge(text: L("System"), symbol: "gearshape", color: .gray, explanation: AccessBadgeText.system)
            case .locked:
                // With the privileged helper on, system-owned apps change without a password: no badge.
                if !model.helperInstalled {
                    InfoBadge(text: L("Needs password"), symbol: "lock.fill", color: .orange, explanation: AccessBadgeText.password)
                }
            case .protected:
                if model.appManagement != .allowed {
                    Button { model.openAppManagementSettings() } label: {
                        Badge(text: L("Needs permission"), symbol: "hand.raised.fill", color: .purple)
                    }
                    .buttonStyle(.plain)
                    .modifier(PointingHandCursor(active: true))
                    .help(AccessBadgeText.permission + " " + L("Click to open the settings."))
                    .accessibilityHint("Opens System Settings › Privacy & Security › App Management")
                }
            }
            if app.isAppStore { Badge(text: L("App Store"), symbol: "bag", color: .blue) }
            if model.lowQualityWarning(app.path) != nil {
                Badge(text: L("Low glass"), symbol: "exclamationmark.triangle", color: .yellow).help(GlassQuality.advice)
            }
            if model.settings[app.path]?.custom != nil { Badge(text: L("Image"), symbol: "photo", color: .teal) }
            if model.recipe(for: app.path) != nil { Badge(text: L("Recipe"), symbol: "list.bullet.rectangle", color: .indigo).help("A recipe tunes this app's glass glyph") }
            if model.lostPaths.contains(app.path) { Badge(text: L("Needs re-apply"), symbol: "arrow.clockwise", color: .red) }
            else if model.appliedPaths.contains(app.path) { Badge(text: L("Applied"), symbol: "checkmark", color: .green) }
        }
        .frame(height: 18)
    }

    private func icon(_ img: NSImage?) -> some View {
        Group {
            if let img { Image(nsImage: img).resizable().interpolation(.high) } else { Color.clear }
        }
        .frame(width: 72, height: 72)
    }
}

/// What the access badges on app tiles mean (tooltips, popovers and the legend in the Filter menu).
enum AccessBadgeText {
    static var password: String { L("Owned by the system. macOS will ask for your Mac password when you apply (Hue never sees it).") }
    static var permission: String { L("macOS protects this app. Allow Hue once in System Settings › Privacy & Security › App Management.") }
    static var system: String { L("A macOS system app. macOS doesn't let any app change its icon.") }
}

/// A badge you can hover for a tooltip or click for the same explanation in a popover.
struct InfoBadge: View {
    let text: String, symbol: String, color: Color, explanation: String
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: { Badge(text: text, symbol: symbol, color: color) }
            .buttonStyle(.plain)
            .modifier(PointingHandCursor(active: true))
            .help(explanation)
            .accessibilityHint(explanation)
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                Label(explanation, systemImage: symbol)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260, alignment: .leading).padding(12)
            }
    }
}

struct Badge: View {
    let text: String, symbol: String, color: Color
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption2.weight(.medium))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

struct InspectorView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(BackdropTile.key) private var backdrop = PreviewSheet.Backdrop.wallpaper.rawValue
    @State private var showMoreStyles = false
    @State private var showImage = false
    @State private var showTune = ProcessInfo.processInfo.environment["HUE_DEMO_TUNE"] != nil

    static let basicStyles: [IconStyle] = [.original, .tint, .monochrome, .clear, .clearDark, .tinted, .dark]
    static let advancedStyles: [IconStyle] = [.duotone, .glass]

    private func blocked(_ app: AppEntry) -> Bool { app.access == .protected && model.appManagement != .allowed }

    /// Why the app can't be changed (or needs a password), in plain words.
    @ViewBuilder private func accessNote(_ app: AppEntry) -> some View {
        switch app.access {
        case .writable: EmptyView()
        case .system:
            Label("This is a macOS system app. macOS doesn't let any app change its icon.", systemImage: "gearshape")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .locked:
            if model.helperInstalled {
                Label("Owned by the system. The Hue helper changes it without a password.", systemImage: "checkmark.shield")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Owned by the system. macOS will ask for your password when you apply.", systemImage: "lock.fill")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case .protected:
            if blocked(app) {
                Label("macOS blocks changes to this app until you turn Hue on in System Settings › Privacy & Security › App Management.",
                      systemImage: "hand.raised.fill")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The English style names fit three equal columns. Longer names (German, French…) wrap in rows instead, so no
    /// pill overflows its neighbor.
    private static let namesFitGrid: Bool = {
        let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold)
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        let widest = (basicStyles + advancedStyles).map { width($0.label) }.max() ?? 0
        return widest <= width("Clear Dark") + 2
    }()

    private func styleButton(_ app: AppEntry, _ s: IconSettings, _ style: IconStyle, fill: Bool) -> some View {
        Button {
            var n = s; n.style = style
            // A white tint would make Tinted look like Clear: start from the theme color.
            if style == .tinted && min(n.primary.r, n.primary.g, n.primary.b) > 0.9 { n.primary = Theme.tintedColor }
            model.update(app.path, n)
        } label: {
            Text(style.label).frame(maxWidth: fill ? .infinity : nil)
        }
        .buttonStyle(.glassPill(selected: s.style == style))
        .help(s.style == style ? L("\(style.label) is selected") : L("Preview \(style.label) for this app"))
    }

    @ViewBuilder private func styleGrid(_ app: AppEntry, _ s: IconSettings, styles: [IconStyle]) -> some View {
        if Self.namesFitGrid {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(styles) { styleButton(app, s, $0, fill: true) }
            }
        } else {
            FlowLayout(spacing: 6) {
                ForEach(styles) { styleButton(app, s, $0, fill: false) }
            }
        }
    }

    /// The one primary action of the panel.
    @ViewBuilder private func applyRow(_ app: AppEntry) -> some View {
        HStack {
            if blocked(app) {
                HueButton(L("Allow in System Settings…"), kind: .prominent,
                          help: L("Opens Privacy & Security › App Management. Turn Hue on, then come back.")) {
                    model.openAppManagementSettings()
                }
            } else {
                let askPassword = app.access.needsAdmin && !model.helperInstalled
                HueButton(askPassword ? L("Apply… (password)") : L("Apply to this app"), kind: .prominent,
                          help: askPassword ? L("macOS asks for your administrator password. Hue never sees it.")
                                            : L("Write this icon now. You can restore the original any time.")) {
                    model.apply([app.path])
                }
                .disabled(model.busy)
            }
            if model.appliedPaths.contains(app.path) {
                HueButton(L("Restore original"), help: L("Put back this app's original icon")) { model.restore(app.path) }
            }
        }
        .padding(.top, 4)
    }

    var body: some View {
        if let app = model.selectedApp {
            let s = model.settings[app.path] ?? .original
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.name).font(.title2.bold())
                    Text(app.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    HStack {
                        big(model.before[app.path], L("Before"))
                        big(model.after[app.path], L("After"))
                    }
                    .padding(.vertical, 8)
                    .background(BackdropTile(kind: backdrop, cornerRadius: 12))
                    // Clear styles are see-through: preview them on the kind of background they will sit on.
                    Picker("Preview on", selection: $backdrop) {
                        Text("Wallpaper").tag(PreviewSheet.Backdrop.wallpaper.rawValue)
                        Text("Light").tag(PreviewSheet.Backdrop.light.rawValue)
                        Text("Dark").tag(PreviewSheet.Backdrop.dark.rawValue)
                    }
                    .pickerStyle(.segmented)
                    accessNote(app)
                    if app.access.isChangeable {
                        // Plain buttons rather than a segmented Picker: the segmented control could fire a
                        // spurious change when the inspector re-rendered for another app.
                        Text("Style").font(.headline)
                        styleGrid(app, s, styles: Self.basicStyles)
                        DisclosureGroup("More styles", isExpanded: Binding(get: { showMoreStyles || Self.advancedStyles.contains(s.style) },
                                                                          set: { showMoreStyles = $0 })) {
                            styleGrid(app, s, styles: Self.advancedStyles).padding(.top, 4)
                        }
                        .font(.callout)
                        if let label = s.style.primaryColorLabel {
                            ColorPicker(label, selection: colorBinding(app.path, \.primary), supportsOpacity: false)
                        }
                        if s.style == .duotone {
                            ColorPicker("Highlights", selection: colorBinding(app.path, \.secondary), supportsOpacity: false)
                        }
                        if s.mosaic != nil {
                            HStack {
                                Label("Part of a photo mosaic", systemImage: "square.split.2x1").font(.callout)
                                Spacer()
                                HueButton(L("Remove"), help: L("Back to the plain style")) { var n = s; n.mosaic = nil; model.update(app.path, n) }
                            }
                        } else if GlassMaterial.supports(s.style) {
                            MaterialPicker(app: app, settings: s)
                        }
                        if s.style.usesPlate {
                            DisclosureGroup("Tune glyph", isExpanded: Binding(get: { showTune }, set: { showTune = $0 })) {
                                TuneSection(app: app, settings: s).padding(.top, 4)
                            }
                            .font(.callout)
                        }
                        if let q = model.lowQualityWarning(app.path) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(GlassQuality.advice, systemImage: "exclamationmark.triangle.fill")
                                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                Text(Self.qualityLine(q))
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        DisclosureGroup("Use your own image", isExpanded: Binding(get: { showImage || s.custom != nil }, set: { showImage = $0 })) {
                            CustomImageSection(app: app, settings: s).padding(.top, 4)
                        }
                        .font(.callout)
                        applyRow(app)
                    }
                }
                .padding(16)
                .glassSurface(cornerRadius: 22)
                .padding(10)
            }
            // Keep the ScrollView from touching the top safe-area edge under the toolbar. When it does, the
            // inspector's content is drawn one toolbar height (~52pt) lower than where clicks and hover land,
            // so every control in the sidebar seemed to react to the pointer above it.
            .padding(.top, 1)
            .background(HueWindowBackground(themeID: model.activeThemeID))
        } else {
            ContentUnavailableView("No app selected", systemImage: "cursorarrow.click.2",
                                   description: Text("Click an app on the left to see it bigger, pick its own style or color, or use your own image."))
                .background(HueWindowBackground(themeID: model.activeThemeID))
        }
    }

    private static func qualityLine(_ q: GlassQuality) -> String {
        let score: Int = Int((q.score * 100).rounded())
        if q.reasons.isEmpty { return L("Glass quality \(score)/100") }
        let reasons: String = q.reasons.formatted(.list(type: .and, width: .narrow))
        return L("Glass quality \(score)/100: \(reasons)")
    }

    private func big(_ img: NSImage?, _ label: String) -> some View {
        VStack {
            if let img { Image(nsImage: img).resizable().interpolation(.high).frame(width: 120, height: 120) }
            Text(label).font(.caption.weight(.medium))
                .foregroundStyle(backdrop == PreviewSheet.Backdrop.light.rawValue ? Color.secondary : Color.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity)
    }

    private func colorBinding(_ path: String, _ key: WritableKeyPath<IconSettings, RGBA>) -> Binding<Color> {
        Binding(
            get: { let c = (model.settings[path] ?? .original)[keyPath: key]; return Color(.sRGB, red: c.r, green: c.g, blue: c.b) },
            set: { color in
                guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
                var s = model.settings[path] ?? .original
                s[keyPath: key] = RGBA(Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
                model.update(path, s)
            })
    }
}

/// Explains App Management and sends the user to the right settings pane.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised.app.fill").font(.system(size: 40)).foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Hue to change your apps").font(.title2.bold())
                    Text(statusLine).font(.callout).foregroundStyle(model.appManagement == .allowed ? .green : .secondary)
                }
            }
            Text("macOS protects \(model.protectedCount) of your apps from being modified by other apps. To recolor their icons, turn Hue on under **App Management**.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                step(1, "Click **Open System Settings** below.")
                step(2, "In **Privacy & Security › App Management**, turn on **Hue**. (Use **+** to add it if it is not listed.)")
                step(3, "Come back to Hue. It checks again automatically.")
            }
            Text("Hue only writes each app's Finder icon. It never changes the app's code, and **Restore all** puts every icon back.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                HueButton(L("Not now"), help: L("You can still change apps that aren't protected")) { model.dismissOnboarding() }
                Spacer()
                HueButton(L("Check again"), help: L("Hue also checks by itself when you come back")) { model.checkAppManagement() }
                HueButton(L("Open System Settings"), kind: .prominent, help: L("Opens Privacy & Security › App Management")) {
                    model.openAppManagementSettings()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .glassSurface(cornerRadius: 24)
        .padding(12)
        .frame(width: 544)
        .environment(\.hueAccent, WidgetTheme.named(model.activeThemeID).accent)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .presentationBackground(.clear)
    }

    private var statusLine: String {
        switch model.appManagement {
        case .allowed: L("Allowed. You are all set.")
        case .denied: L("Currently blocked by macOS.")
        case .unknown: L("Not checked yet.")
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(n)").font(.callout.bold()).frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor.opacity(0.18)))
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Settings window (Hue › Settings…).
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var catalogURL = UserDefaults.standard.string(forKey: RecipeStore.catalogURLKey) ?? ""
    @AppStorage(HueAppearance.solidWindowKey) private var solidWindow = false

    var body: some View {
        Form {
            Section("Appearance") {
                Toggle("Solid window (no transparency)", isOn: $solidWindow)
                Text("Turns off the see-through glass in Hue's own windows so text is easier to read. Your icons and widgets are not affected.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("After app updates") {
                Toggle("Re-apply my icons automatically", isOn: Binding(get: { model.autoReapply },
                                                                       set: { model.setAutoReapply($0) }))
                Text("Updates usually replace an app and drop its custom icon. When this is on, a small Hue helper starts at login, sits in the menu bar, watches /Applications and ~/Applications, and re-applies your saved styles. Apps that need an administrator password are not changed silently; the menu bar shows them instead.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.helperInstalled {
                    Text("With the Hue helper on, apps owned by the system are re-applied too, without a password.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("Liquid Glass rendering") {
                Toggle("Use Apple's renderer when Xcode/Icon Composer is installed (optional)",
                       isOn: Binding(get: { model.useIconComposer }, set: { model.setUseIconComposer($0) }))
                    .disabled(!IconComposer.isAvailable && !model.useIconComposer)
                    .help(IconComposer.isAvailable || model.useIconComposer ? ""
                          : L("Unavailable: Icon Composer isn't on this Mac. Install it (below), then come back."))
                LabeledContent("Icon Composer") {
                    if IconComposer.isAvailable {
                        Label("Found", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        HStack {
                            Text("Not installed").foregroundStyle(.secondary)
                            // Show how to make the option available instead of only greying it out.
                            Link("Get Icon Composer", destination: URL(string: "https://developer.apple.com/icon-composer/")!)
                                .help("Free from Apple. Also included with Xcode.")
                        }
                    }
                }
                Text("Off by default: Hue draws every style itself. If you turn this on and Icon Composer is on your Mac (it comes with Xcode, or as a free app from Apple), Hue asks Apple's own tool to draw Clear, Clear Dark, Tinted and Dark. Hue doesn't include or download any Apple tools.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Recipes") {
                TextField("Catalog URL", text: $catalogURL, prompt: Text(RecipeStore.defaultCatalogURL))
                    .onSubmit { UserDefaults.standard.set(catalogURL, forKey: RecipeStore.catalogURLKey) }
                    .onChange(of: catalogURL) { UserDefaults.standard.set(catalogURL, forKey: RecipeStore.catalogURLKey) }
                Text("Browse recipes downloads this index.json (https only) and keeps a copy for offline use. Recipes are checked against the recipe schema and their checksums; they contain only numbers, colors and text, and Hue never runs anything from them.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !catalogURL.isEmpty {
                    Button("Use the default catalog") { catalogURL = "" }
                }
            }
            Section("Permissions") {
                LabeledContent("App Management") {
                    Text(model.appManagement == .allowed ? L("Allowed") : model.appManagement == .denied ? L("Blocked") : L("Unknown"))
                        .foregroundStyle(model.appManagement == .allowed ? .green : .orange)
                }
                if model.appManagement != .allowed {
                    Button("Open App Management settings") { model.openAppManagementSettings() }
                        .help("Turn Hue on in Privacy & Security › App Management")
                }
                Text("Apps owned by the system (App Store apps, many installers) are changed through the standard macOS administrator prompt. You type your password into the system dialog; Hue never sees or stores it.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                PrivilegedHelperSettings()
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(width: 520)
        .padding(.vertical, 8)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .background(TransparentWindow())
    }
}

/// The background behind icon previews: a macOS-like wallpaper, light, or dark. Translucent styles only make
/// sense against something, so previews show what will be behind the icon.
struct BackdropTile: View {
    static let key = "previewBackdrop"
    let kind: String
    var cornerRadius: CGFloat = 10

    private static let images: [String: NSImage] = Dictionary(uniqueKeysWithValues: PreviewSheet.Backdrop.allCases.map { b in
        var bmp = Bitmap(width: 320, height: 200)
        bmp.withContext { PreviewSheet.paint(b, in: $0, rect: CGRect(x: 0, y: 0, width: 320, height: 200)) }
        return (b.rawValue, NSImage(cgImage: bmp.makeCGImage()))
    })

    var body: some View {
        Group {
            if let img = Self.images[kind] { Image(nsImage: img).resizable() } else { Color.clear }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// Tells which renderer draws the selected Liquid Glass style, and how to get Apple's.
struct RendererNote: View {
    @EnvironmentObject var model: AppModel
    let style: IconStyle

    var body: some View {
        if IconRenderer.effectiveEngine(for: style) == .apple {
            Label("Rendered by Apple's Icon Composer", systemImage: "sparkles")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Label("Drawn by Hue", systemImage: "paintbrush").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Loads the first image file URL from a drop.
func loadDroppedImage(_ providers: [NSItemProvider], _ use: @escaping @MainActor (URL) -> Void) -> Bool {
    guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
    _ = p.loadObject(ofClass: URL.self) { url, _ in
        guard let url, SampleIcons.isImagePath(url.path) || ["gif", "webp", "bmp", "heif"].contains(url.pathExtension.lowercased()) else { return }
        Task { @MainActor in use(url) }
    }
    return true
}

/// Per-app imported image: drop or choose a file, fit or glyph, padding.
struct CustomImageSection: View {
    @EnvironmentObject var model: AppModel
    let app: AppEntry
    let settings: IconSettings
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let c = settings.custom {
                HStack(alignment: .top, spacing: 10) {
                    if let img = CustomImageStore.shared.image(named: c.file) {
                        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Use as", selection: Binding(get: { c.mode }, set: { var n = c; n.mode = $0; model.setCustom(app.path, n) })) {
                            Text("Icon").tag(CustomIcon.Mode.fit)
                            Text("Glyph").tag(CustomIcon.Mode.glyph)
                        }
                        .pickerStyle(.segmented)
                        .help("Icon: the picture itself, fitted into the squircle. Glyph: the shape that Clear, Clear Dark, Tinted, Dark and Metal put on their glass plate.")
                        HStack {
                            Text("Padding").font(.caption)
                            Slider(value: Binding(get: { c.padding }, set: { var n = c; n.padding = $0; model.setCustom(app.path, n) }), in: 0...0.4)
                        }
                    }
                }
                HStack {
                    HueButton(L("Replace…"), help: L("Choose another image")) { model.chooseImage(for: app.path) }
                    HueButton(L("Remove image"), help: L("Go back to the app's own icon shape")) { model.setCustom(app.path, nil) }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(.secondary)
                    Text("Drop a PNG, JPEG, HEIC, SVG or ICNS here").font(.caption).foregroundStyle(.secondary)
                    HueButton(L("Choose…"), help: L("Pick an image file")) { model.chooseImage(for: app.path) }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.5)))
            }
            Text("Images are copied into Hue's folder. Exported themes include them, so only use images you own or may share.")
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { loadDroppedImage($0) { model.importImage($0, for: app.path) } }
    }
}

/// Makes the hosting window see-through so the behind-window blur shows. Solid with Reduce Transparency or when
/// Settings › Appearance › Solid window is on; switching the setting updates open windows right away.
struct TransparentWindow: View {
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(HueAppearance.solidWindowKey) private var solidWindow = false

    var body: some View { WindowOpacity(solid: systemReduceTransparency || solidWindow) }
}

private struct WindowOpacity: NSViewRepresentable {
    var solid: Bool
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { apply(to: v) }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) { DispatchQueue.main.async { apply(to: nsView) } }
    private func apply(to v: NSView) {
        guard let w = v.window else { return }
        w.isOpaque = solid
        w.backgroundColor = solid ? .windowBackgroundColor : .clear
        w.titlebarAppearsTransparent = !solid
    }
}

/// Lays out its children left to right and wraps to a new row when the next one doesn't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let size = v.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { rows.append([]); x = 0 }
            rows[rows.count - 1].append((i, size))
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        var height: CGFloat = 0
        var used: CGFloat = 0
        for (n, row) in rows.enumerated() {
            var rowWidth: CGFloat = 0
            var rowHeight: CGFloat = 0
            for item in row {
                rowWidth += item.size.width
                rowHeight = max(rowHeight, item.size.height)
            }
            rowWidth += spacing * CGFloat(max(0, row.count - 1))
            used = max(used, rowWidth)
            height += rowHeight + (n > 0 ? spacing : 0)
        }
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            var h: CGFloat = 0
            for item in row { h = max(h, item.size.height) }
            for item in row {
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += h + spacing
        }
    }
}

/// Sheets shown over the main window.
enum HueSheet: String, Identifiable {
    case recipes, photoTheme = "photo-theme", mosaic
    var id: String { rawValue }
}
