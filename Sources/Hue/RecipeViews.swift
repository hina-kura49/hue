import SwiftUI
import AppKit
import HueCore
import HueWidgets

// MARK: - Tune panel (inspector)

/// Live glyph tuning for one app, plus its recipe: use/turn off, save, export, import.
struct TuneSection: View {
    @EnvironmentObject var model: AppModel
    let app: AppEntry
    let settings: IconSettings
    @State private var showRegion = false

    private var tuning: GlyphTuning { settings.tuning ?? GlyphTuning() }

    private func set(_ change: (inout GlyphTuning) -> Void) {
        var t = tuning
        change(&t)
        model.setTuning(app.path, t)
    }

    private func slider(_ title: LocalizedStringKey, value: Double, range: ClosedRange<Double>, help: LocalizedStringKey,
                        _ apply: @escaping (inout GlyphTuning, Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(value, format: .number.precision(.fractionLength(2))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value }, set: { v in set { apply(&$0, v) } }), in: range)
                .controlSize(.small)
        }
        .help(Text(help))
    }

    var body: some View {
        let _ = model.recipeRevision
        let installed = model.recipes.installedRecipe(for: app.bundleID)
        VStack(alignment: .leading, spacing: 10) {
            recipeStatus(installed)
            Picker("Glyph from", selection: Binding(get: { tuning.effectiveSource }, set: { v in set { $0.source = v == .auto ? nil : v } })) {
                ForEach(GlyphTuning.Source.allCases) { Text($0.label).tag($0) }
            }
            .help("Where the glass glyph comes from. Automatic works for most icons; pick a color or the brightest parts when it doesn't.")
            switch tuning.effectiveSource {
            case .auto:
                slider("Threshold", value: tuning.effectiveThreshold, range: 0.05...0.9,
                       help: "How different from the background a pixel must be to count as glyph. Lower keeps more.") { $0.threshold = $1 }
            case .color:
                HStack {
                    ColorPicker("Glyph color", selection: Binding(
                        get: { let c = RGBA(hex: tuning.color ?? "#ffffff"); return Color(.sRGB, red: c.r, green: c.g, blue: c.b) },
                        set: { color in
                            guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
                            set { $0.color = RGBA(Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent)).hex.uppercased() }
                        }), supportsOpacity: false)
                }
                slider("Tolerance", value: tuning.effectiveTolerance, range: 0.02...0.8,
                       help: "How far from the glyph color a pixel may be and still count.") { $0.tolerance = $1 }
            case .luminance, .alpha:
                EmptyView()
            }
            Toggle("Invert (use the background as the glyph)", isOn: Binding(get: { tuning.isInverted }, set: { v in set { $0.invert = v ? true : nil } }))
                .font(.callout)
                .disabled(tuning.effectiveSource == .alpha)
            slider("Ignore border", value: tuning.effectiveInset, range: 0...0.3,
                   help: "Leaves out the icon's edge: frames, rims and glows.") { $0.inset = $1 }
            slider("Padding", value: tuning.effectivePadding, range: 0...0.5,
                   help: "Extra room around the glyph on the new glass plate.") { $0.padding = $1 }
            DisclosureGroup("Only part of the icon", isExpanded: Binding(get: { showRegion || tuning.region != nil }, set: { showRegion = $0 })) {
                regionControls.padding(.top, 4)
            }
            .font(.callout)
            qualityLine
            HStack {
                HueButton("Reset", unavailable: settings.tuning == nil ? String(localized: "Nothing tuned yet.") : nil,
                          help: "Back to the recipe, or to automatic separation") {
                    model.setTuning(app.path, model.recipeTuning(app.path, settings.style))
                }
                HueButton("Save as recipe", unavailable: app.bundleID == nil ? String(localized: "This app has no bundle ID.") : nil,
                          help: "Remember this tuning for this app on this Mac. Hue uses it every time you style the app.") {
                    model.saveRecipe(app.path)
                }
            }
            HStack {
                HueButton("Export recipe…", unavailable: app.bundleID == nil ? String(localized: "This app has no bundle ID.") : nil,
                          help: "Save the tuning as a small JSON file (no images) to share or contribute to the catalog") {
                    model.exportRecipe(app.path)
                }
                HueButton("Import…", help: "Install a recipe file") { model.importRecipeFile() }
            }
        }
    }

    @ViewBuilder private func recipeStatus(_ installed: Recipe?) -> some View {
        if let r = installed {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: Binding(get: { !model.recipes.isDisabled(r.bundleID) }, set: { model.setRecipeEnabled(app.path, $0) })) {
                    Label(r.author.map { String(localized: "Recipe by \($0)") } ?? String(localized: "Recipe installed"), systemImage: "list.bullet.rectangle")
                        .font(.callout.weight(.medium))
                }
                .toggleStyle(.switch).controlSize(.small)
                .help("Turn the recipe off to see Hue's automatic separation for this app")
                if let notes = r.notes, !notes.isEmpty {
                    Text(notes).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let rec = r.recommended, let style = rec.style, style != settings.style || (rec.material.map { $0 != (settings.material ?? .frosted) } ?? false) {
                    HStack(spacing: 6) {
                        Text("Suggested: \(style.label)\(rec.material.map { " · " + $0.label } ?? "")").font(.caption)
                        HueButton("Use", help: "Switch this app to the recipe's suggested style") {
                            var s = settings
                            s.style = style
                            if let m = rec.material, GlassMaterial.supports(style), m != .photo { s.material = m == .frosted ? nil : m }
                            if let c = r.tweak(for: style)?.color { s.primary = RGBA(hex: c) }
                            else if style == .tinted, min(s.primary.r, s.primary.g, s.primary.b) > 0.9 { s.primary = Theme.tintedColor }
                            model.update(app.path, s)
                        }
                    }
                }
            }
        } else {
            Text("No recipe for this app. Tune the glyph below, or find one in Browse recipes.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var regionControls: some View {
        let r = tuning.region ?? .whole
        func bind(_ key: WritableKeyPath<GlyphTuning.Region, Double>) -> Binding<Double> {
            Binding(get: { r[keyPath: key] }, set: { v in
                set { t in
                    var n = t.region ?? .whole
                    n[keyPath: key] = v
                    n.width = min(max(n.width, 0.05), 1 - n.x); n.height = min(max(n.height, 0.05), 1 - n.y)
                    t.region = n == .whole ? nil : n
                }
            })
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Pick the part of the icon that holds the mark; Hue centers it on the glass.")
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 2) {
                GridRow { Text("Left").font(.caption); Slider(value: bind(\.x), in: 0...0.9).controlSize(.mini) }
                GridRow { Text("Top").font(.caption); Slider(value: bind(\.y), in: 0...0.9).controlSize(.mini) }
                GridRow { Text("Width").font(.caption); Slider(value: bind(\.width), in: 0.05...1).controlSize(.mini) }
                GridRow { Text("Height").font(.caption); Slider(value: bind(\.height), in: 0.05...1).controlSize(.mini) }
            }
            if tuning.region != nil {
                HueButton("Whole icon", help: "Use the whole icon again") { set { $0.region = nil } }
            }
        }
    }

    @ViewBuilder private var qualityLine: some View {
        if let q = model.tunedQuality[app.path] ?? model.quality[app.path] {
            let pct = Int((q.score * 100).rounded())
            Label("Glass quality \(pct)/100" + (q.isLow ? " · low" : ""), systemImage: q.isLow ? "exclamationmark.triangle" : "checkmark.seal")
                .font(.caption).foregroundStyle(q.isLow ? Color.orange : Color.secondary)
                .help(q.reasons.joined(separator: ", "))
        }
    }
}

// MARK: - Browse recipes

/// The community catalog: fetches index.json (cached for offline use), shows which installed apps have recipes.
@MainActor
final class RecipeBrowser: ObservableObject {
    @Published var index: RecipeIndex?
    @Published var loading = false
    @Published var message: String?
    @Published var offlineSince: Date?
    @Published var busyIDs: Set<String> = []
    @Published var catalogURL = RecipeStore.catalogURL

    func load() async {
        loading = true
        defer { loading = false }
        if index == nil, let cached = RecipeStore.shared.cachedIndex() { index = cached.index; offlineSince = cached.date }
        guard let url = URL(string: catalogURL), RecipeCatalog.isAllowed(url) else {
            message = RecipeCatalog.FetchError.badURL.localizedDescription; return
        }
        do {
            let (idx, data) = try await RecipeCatalog.fetchIndex(url)
            RecipeStore.shared.cacheIndex(data)
            index = idx; offlineSince = nil; message = nil
        } catch {
            if let cached = RecipeStore.shared.cachedIndex() {
                index = cached.index; offlineSince = cached.date
                message = String(localized: "Offline: showing the catalog from \(cached.date.formatted(date: .abbreviated, time: .shortened)).")
            } else {
                message = String(localized: "Couldn't load the catalog: \(error.localizedDescription)")
            }
        }
    }

    func install(_ entry: RecipeIndex.Entry, model: AppModel) async {
        guard let url = URL(string: catalogURL) else { return }
        busyIDs.insert(entry.bundleID)
        defer { busyIDs.remove(entry.bundleID) }
        do {
            let data = try await RecipeCatalog.fetchRecipe(entry, indexURL: url)
            try RecipeStore.shared.install(data, origin: "catalog")
            model.recipesChanged(bundleIDs: [entry.bundleID])
            message = String(localized: "Installed the recipe for \(entry.name).")
        } catch {
            message = "\(entry.name): \(error.localizedDescription)"
        }
    }

    func remove(_ bundleID: String, model: AppModel) {
        RecipeStore.shared.remove(bundleID)
        model.recipesChanged(bundleIDs: [bundleID])
    }
}

struct RecipeBrowserView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser = RecipeBrowser()
    @State private var onlyMine = true
    @State private var urlText = ""
    @State private var search = ""

    private var installedIDs: Set<String> { Set(model.apps.compactMap(\.bundleID)) }

    private var rows: [RecipeIndex.Entry] {
        let all = browser.index?.recipes ?? []
        let q = search.trimmingCharacters(in: .whitespaces)
        return all.filter { e in
            (!onlyMine || installedIDs.contains(e.bundleID))
                && (q.isEmpty || e.name.localizedCaseInsensitiveContains(q) || e.bundleID.localizedCaseInsensitiveContains(q))
        }
        .sorted { a, b in
            let ia = installedIDs.contains(a.bundleID), ib = installedIDs.contains(b.bundleID)
            return ia != ib ? ia : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        let _ = model.recipeRevision
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Browse recipes").font(.title2.bold())
                    Text("Community tuning for apps whose glass glyph needs help. Recipes are data only — no images, no code.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if browser.loading { ProgressView().controlSize(.small) }
                HueButton("Refresh", help: "Download the catalog again") { Task { await browser.load() } }
            }
            HStack {
                Toggle("Only apps on this Mac", isOn: $onlyMine).toggleStyle(.checkbox)
                Spacer()
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            if let m = browser.message {
                Label(m, systemImage: browser.offlineSince == nil ? "info.circle" : "wifi.slash")
                    .font(.callout).foregroundStyle(.secondary)
            }
            List(rows) { entry in row(entry) }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 260)
                .overlay {
                    if rows.isEmpty && !browser.loading {
                        ContentUnavailableView(onlyMine ? LocalizedStringKey("No recipes for your apps yet") : LocalizedStringKey("No recipes"), systemImage: "list.bullet.rectangle",
                                               description: Text("Tune an app in the inspector and use Export recipe… to contribute one."))
                    }
                }
            installedSection
            HStack(spacing: 8) {
                TextField("https://… recipe URL", text: $urlText).textFieldStyle(.roundedBorder)
                HueButton("Import from URL", unavailable: urlText.hasPrefix("https://") ? nil : String(localized: "Enter an https:// address first."),
                          help: "Download one recipe file (up to 32 KB) and install it after checking it") {
                    Task { await model.importRecipe(from: urlText); urlText = "" }
                }
                HueButton("Import file…", help: "Install recipe files from disk") { model.importRecipeFile() }
                Spacer()
                HueButton("Done", kind: .prominent, help: "Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("Catalog: \(browser.catalogURL)").font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                .help("Change it in Hue › Settings › Recipes")
        }
        .padding(22)
        .glassSurface(cornerRadius: 24)
        .padding(12)
        .frame(minWidth: 600, idealWidth: 680, maxWidth: 860, minHeight: 560, idealHeight: 620)
        .environment(\.hueAccent, WidgetTheme.named(model.activeThemeID).accent)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .presentationBackground(.clear)
        .task { await browser.load() }
    }

    @ViewBuilder private func row(_ entry: RecipeIndex.Entry) -> some View {
        let status = RecipeCatalog.status(of: entry, store: model.recipes, installedBundleIDs: installedIDs)
        HStack(spacing: 10) {
            appIcon(entry.bundleID)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name).font(.callout.weight(.semibold))
                    if let st = entry.recommendedStyle.flatMap(IconStyle.init(rawValue:)) {
                        Badge(text: st.label, symbol: "paintbrush", color: .blue)
                    }
                    if status == .notInstalledApp { Badge(text: String(localized: "Not on this Mac"), symbol: "questionmark.app", color: .gray) }
                }
                if let n = entry.notes { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                Text("\(entry.bundleID) · rev \(entry.revision)\(entry.author.map { " · " + $0 } ?? "")")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            if browser.busyIDs.contains(entry.bundleID) {
                ProgressView().controlSize(.small)
            } else {
                switch status {
                case .available, .notInstalledApp:
                    HueButton("Install", kind: status == .available ? .prominent : .normal,
                              help: "Download, check and install this recipe") { Task { await browser.install(entry, model: model) } }
                case .updateAvailable:
                    HueButton("Update", kind: .prominent, help: "A newer revision is in the catalog") {
                        Task { await browser.install(entry, model: model) }
                    }
                    removeButton(entry.bundleID)
                case .installed:
                    Label("Installed", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                    removeButton(entry.bundleID)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func removeButton(_ id: String) -> some View {
        HueButton("Remove", help: "Uninstall this recipe; Hue goes back to automatic separation") { browser.remove(id, model: model) }
    }

    @ViewBuilder private func appIcon(_ bundleID: String) -> some View {
        if let a = model.apps.first(where: { $0.bundleID == bundleID }), let img = model.before[a.path] {
            Image(nsImage: img).resizable().frame(width: 36, height: 36)
        } else {
            Image(systemName: "app.dashed").font(.title2).foregroundStyle(.tertiary).frame(width: 36, height: 36)
        }
    }

    /// Recipes installed from files, URLs or the Tune panel (not listed in the catalog).
    @ViewBuilder private var installedSection: some View {
        let listed = Set(browser.index?.recipes.map(\.bundleID) ?? [])
        let local = model.recipes.installed.filter { !listed.contains($0.bundleID) }
        if !local.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your own recipes").font(.headline)
                ForEach(local) { r in
                    HStack {
                        Text(r.name ?? r.bundleID).font(.callout)
                        Text(model.recipes.origin(of: r.bundleID) ?? "").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        removeButton(r.bundleID)
                    }
                }
            }
        }
    }
}
