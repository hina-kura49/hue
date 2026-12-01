import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HueCore
import HueWidgets

/// Up to `limit` apps to preview a look on: checked apps first, then apps Hue can change.
@MainActor
private func previewPaths(_ model: AppModel, limit: Int = 6) -> [String] {
    let checked = model.apps.filter { model.included.contains($0.path) }.map(\.path)
    let rest = model.apps.filter { $0.access.isChangeable && !model.included.contains($0.path) }.map(\.path)
    return Array((checked + rest).prefix(limit))
}

/// A drop zone for a photo, with a Choose… button.
struct PhotoDropZone: View {
    let image: NSImage?
    let height: CGFloat
    let choose: () -> Void
    let dropped: (URL) -> Void
    @State private var targeted = false

    var body: some View {
        ZStack {
            if let image {
                // An overlay on a fixed-size frame keeps the filled photo from widening the layout.
                Color.clear.frame(maxWidth: .infinity).frame(height: height)
                    .overlay(Image(nsImage: image).resizable().aspectRatio(contentMode: .fill))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Drop a photo here").font(.callout).foregroundStyle(.secondary)
                    HueButton("Choose photo…", help: "Pick a photo you own or may use") { choose() }
                }
                .frame(maxWidth: .infinity).frame(height: height)
                .background(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.5)))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { loadDroppedImage($0) { dropped($0) } }
    }
}

// MARK: - Theme from photo

struct PhotoThemeSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var photoFile: String?
    @State private var count = 5
    @State private var name = String(localized: "My photo")
    @State private var variant: PhotoTheme.Variant = .clearTinted
    @State private var includePhoto = false
    @State private var previews: [String: NSImage] = [:]
    @State private var swatches: [Palette.Swatch] = []

    private var photo: CGImage? { photoFile.flatMap { CustomImageStore.shared.image(named: $0) } }
    private var theme: PhotoTheme? {
        guard photoFile != nil, !swatches.isEmpty else { return nil }
        return PhotoTheme.make(name: name.isEmpty ? String(localized: "Photo") : name, palette: swatches.map(\.color), photoFile: photoFile)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Theme from photo").font(.title2.bold())
                Text("Hue picks \(count) colors from your photo and makes a theme for icons and widgets. The theme file holds only the colors.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    PhotoDropZone(image: photo.map { NSImage(cgImage: $0) }, height: 170, choose: {
                        if let f = model.choosePhoto() { setPhoto(f) }
                    }, dropped: { url in if let f = model.storePhoto(url) { setPhoto(f) } })
                    if photo != nil {
                        HStack {
                            Stepper("Colors: \(count)", value: $count, in: 3...5).onChange(of: count) { extract() }
                            Spacer()
                            HueButton("Other photo…", help: "Pick another photo") { if let f = model.choosePhoto() { setPhoto(f) } }
                        }
                    }
                    paletteRow
                    TextField("Theme name", text: $name).textFieldStyle(.roundedBorder)
                }
                .frame(width: 270).clipped()
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Look", selection: $variant) {
                        ForEach(PhotoTheme.Variant.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .onChange(of: variant) { renderPreviews() }
                    previewGrid
                    if let t = theme { widgetSwatch(t) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
            savedThemes
            Toggle("Include the photo in exported files", isOn: $includePhoto).toggleStyle(.checkbox)
                .help("Off: the theme file holds only the palette. On: the photo is embedded too.")
            HStack(spacing: 8) {
                HueButton("Export…", unavailable: theme == nil ? String(localized: "Choose a photo first.") : nil,
                          help: "Save the theme as a file to share") {
                    if let t = theme { model.savePhotoTheme(t); model.exportPhotoTheme(t, includePhoto: includePhoto) }
                }
                HueButton("Import…", help: "Add a photo theme file someone shared") { model.importPhotoTheme() }
                Spacer()
                HueButton("Cancel", help: "Close without changes") { dismiss() }
                HueButton("Save and preview", kind: .prominent, unavailable: theme == nil ? String(localized: "Choose a photo first.") : nil,
                          help: "Save the theme and preview it on your apps. Nothing changes until you press Apply.") {
                    guard let t = theme else { return }
                    model.savePhotoTheme(t)
                    model.applyTheme(t.theme(variant))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .glassSurface(cornerRadius: 24)
        .padding(12)
        .frame(minWidth: 680, idealWidth: 780, maxWidth: 900)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.hueAccent, theme?.accentColor ?? WidgetTheme.named(model.activeThemeID).accent)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .presentationBackground(.clear)
        .onAppear {
            if let demo = ProcessInfo.processInfo.environment["HUE_DEMO_PHOTO"] { setPhoto(demoPhoto(demo, model: model)) }
            if let v = ProcessInfo.processInfo.environment["HUE_DEMO_VARIANT"].flatMap(PhotoTheme.Variant.init(rawValue:)) { variant = v }
            if let n = ProcessInfo.processInfo.environment["HUE_DEMO_PHOTO_NAME"] { name = n }
        }
    }

    private func setPhoto(_ file: String?) {
        guard let file else { return }
        photoFile = file
        extract()
    }

    private func extract() {
        guard let photo else { swatches = []; return }
        swatches = Palette.swatches(photo, count: count)
        renderPreviews()
    }

    private func renderPreviews() {
        guard let t = theme else { return }
        let s = t.settings(variant)
        let jobs = previewPaths(model).compactMap { p in model.sources[p].map { (p, $0, model.withRecipe(s, p)) } }
        Task {
            let out = await Task.detached(priority: .userInitiated) {
                jobs.map { ($0.0, IconRenderer.render($0.1, settings: $0.2, size: 160)) }
            }.value
            var map: [String: NSImage] = [:]
            for (p, img) in out { map[p] = NSImage(cgImage: img) }
            previews = map
        }
    }

    @ViewBuilder private var paletteRow: some View {
        if !swatches.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(swatches.enumerated()), id: \.offset) { _, sw in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 8).fill(Color(.sRGB, red: sw.color.r, green: sw.color.g, blue: sw.color.b))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.5)))
                            .frame(height: 38)
                        Text(sw.color.hex).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                    .help("\(Int((sw.share * 100).rounded()))% of the photo")
                }
            }
        }
    }

    private var previewGrid: some View {
        // Adaptive columns wrap to the space the sheet gives them instead of overflowing it.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64, maximum: 84), spacing: 10)], spacing: 10) {
            ForEach(previewPaths(model), id: \.self) { p in
                Group {
                    if let img = previews[p] ?? model.before[p] { Image(nsImage: img).resizable() } else { Color.clear }
                }
                .aspectRatio(1, contentMode: .fit)
                .opacity(previews[p] == nil ? 0.35 : 1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 180)
        .background(BackdropTile(kind: PreviewSheet.Backdrop.wallpaper.rawValue, cornerRadius: 14))
    }

    private func widgetSwatch(_ t: PhotoTheme) -> some View {
        let w = WidgetTheme.fromPhoto(t)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Widgets").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Text("21°").font(.title.weight(.semibold)).foregroundStyle(.white)
                Capsule().fill(w.accentGradient).frame(height: 6)
            }
            .padding(12)
            .frame(width: 150, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: t.gradientColors.map { Color(.sRGB, red: $0.r, green: $0.g, blue: $0.b) },
                                                                               startPoint: .top, endPoint: .bottom).opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.35)))
            Text("Accent \(t.accent) · glass \(t.glassTint)").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var savedThemes: some View {
        if !model.photoThemes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Saved photo themes").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.photoThemes) { t in
                            Menu {
                                ForEach(PhotoTheme.Variant.allCases) { v in Button(v.label) { model.applyTheme(t.theme(v)); dismiss() } }
                                Divider()
                                Button("Export palette only…") { model.exportPhotoTheme(t, includePhoto: false) }
                                Button("Delete", role: .destructive) { model.deletePhotoTheme(t) }
                            } label: {
                                HStack(spacing: 3) {
                                    ForEach(t.palette.prefix(5), id: \.self) { Circle().fill(Color(.sRGB, red: RGBA(hex: $0).r, green: RGBA(hex: $0).g, blue: RGBA(hex: $0).b)).frame(width: 9, height: 9) }
                                    Text(t.name)
                                }
                            }
                            .menuStyle(.button).buttonStyle(.glassPill).fixedSize()
                        }
                    }
                }
            }
        }
    }
}

/// HUE_DEMO_PHOTO=<file or sample:dusk>: a photo for screenshots.
@MainActor func demoPhoto(_ value: String, model: AppModel) -> String? {
    if value.hasPrefix("sample:"), let kind = SamplePhotos.Kind(rawValue: String(value.dropFirst(7))) {
        return try? CustomImageStore.shared.store(SamplePhotos.render(kind), maxPixels: Mosaic.maxPhotoPixels)
    }
    return model.storePhoto(URL(fileURLWithPath: value))
}

// MARK: - Photo mosaic

struct MosaicSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    enum Order: String, CaseIterable, Identifiable { case dock, alphabetical, manual; var id: String { rawValue } }
    @State private var photoFile: String?
    @State private var order: Order = .dock
    @State private var ordered: [String] = []
    @State private var icons: [String: NSImage] = [:]
    @State private var dockCount = 0
    @State private var renderToken = 0

    private var photo: CGImage? { photoFile.flatMap { CustomImageStore.shared.image(named: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Photo mosaic").font(.title2.bold())
                Text("Each icon's plate shows one slice of your photo, so the apps side by side form the whole picture. The glyph stays on top in white glass.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 16) {
                PhotoDropZone(image: photo.map { NSImage(cgImage: $0) }, height: 150, choose: {
                    if let f = model.choosePhoto() { photoFile = f; render() }
                }, dropped: { url in if let f = model.storePhoto(url) { photoFile = f; render() } })
                .frame(width: 260).clipped()
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Order", selection: $order) {
                        Text("Dock order").tag(Order.dock)
                        Text("A–Z").tag(Order.alphabetical)
                        Text("Manual").tag(Order.manual)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: order) { reorder() }
                    Text(orderNote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    List {
                        ForEach(Array(ordered.enumerated()), id: \.element) { i, p in
                            HStack(spacing: 8) {
                                Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 20)
                                if let img = model.before[p] { Image(nsImage: img).resizable().frame(width: 20, height: 20) }
                                Text(model.app(p)?.name ?? p).font(.callout)
                                Spacer()
                                Button { ordered.removeAll { $0 == p }; order = .manual; render() } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.plain).help("Leave this app out")
                            }
                        }
                        .onMove { from, to in ordered.move(fromOffsets: from, toOffset: to); order = .manual; render() }
                    }
                    .listStyle(.inset).scrollContentBackground(.hidden).frame(height: 150)
                    HStack {
                    Menu("Add app") {
                        ForEach(model.apps.filter { $0.access.isChangeable && !ordered.contains($0.path) }) { a in
                            Button(a.name) { ordered.append(a.path); order = .manual; render() }
                        }
                    }
                    .menuStyle(.button).buttonStyle(.glassPill).fixedSize()
                    .disabled(ordered.count >= Mosaic.maxIcons)
                    Spacer()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
            Text("Preview").font(.headline)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(ordered, id: \.self) { p in
                        Group {
                            if let img = icons[p] { Image(nsImage: img).resizable() } else { Color.white.opacity(0.08) }
                        }
                        .frame(width: 64, height: 64)
                    }
                }
                .padding(12)
            }
            .background(BackdropTile(kind: PreviewSheet.Backdrop.wallpaper.rawValue, cornerRadius: 14))
            HStack {
                Text(ordered.count == 1 ? LocalizedStringKey("1 app") : LocalizedStringKey("\(ordered.count) apps")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                HueButton("Cancel", help: "Close without changes") { dismiss() }
                HueButton("Preview on apps", kind: .prominent,
                          unavailable: photo == nil ? String(localized: "Choose a photo first.") : ordered.count < 2 ? String(localized: "Pick at least two apps.") : nil,
                          help: "Put the mosaic on these apps' previews. Nothing changes until you press Apply.") {
                    guard let f = photoFile else { return }
                    model.applyMosaic(photo: f, ordered: ordered)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .glassSurface(cornerRadius: 24)
        .padding(12)
        .frame(minWidth: 680, idealWidth: 760, maxWidth: 900)
        .environment(\.hueAccent, WidgetTheme.named(model.activeThemeID).accent)
        .background(HueWindowBackground(themeID: model.activeThemeID))
        .presentationBackground(.clear)
        .onAppear {
            reorder()
            if let demo = ProcessInfo.processInfo.environment["HUE_DEMO_PHOTO"] { photoFile = demoPhoto(demo, model: model); render() }
        }
    }

    private var orderNote: String {
        switch order {
        case .dock: dockCount >= 2 ? String(localized: "\(dockCount) apps from your Dock, left to right (Hue only reads the Dock's settings).")
                                  : String(localized: "Hue couldn't read your Dock's apps; using A–Z instead.")
        case .alphabetical: String(localized: "Checked apps (or the first 10 apps Hue can change), A–Z.")
        case .manual: String(localized: "Drag rows to reorder, or add and remove apps.")
        }
    }

    private func reorder() {
        let (dock, rest) = model.mosaicCandidates()
        dockCount = dock.count
        switch order {
        case .dock where dock.count >= 2:
            ordered = Array(dock.prefix(Mosaic.maxIcons).map(\.path))
        case .dock, .alphabetical:
            let checked = model.apps.filter { model.included.contains($0.path) && $0.access.isChangeable }
            let base = checked.count >= 2 ? checked : Array((dock + rest).prefix(10))
            ordered = base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.map(\.path)
        case .manual:
            if ordered.isEmpty { ordered = Array(rest.prefix(8).map(\.path)) }
        }
        render()
    }

    private func render() {
        guard let f = photoFile else { return }
        renderToken += 1
        let token = renderToken
        let list = ordered
        let all = Mosaic.settings(photo: f, count: list.count)
        let jobs = zip(list, all).compactMap { p, s in model.sources[p].map { (p, $0, s) } }
        Task {
            let out = await Task.detached(priority: .userInitiated) {
                jobs.map { ($0.0, IconRenderer.render($0.1, settings: $0.2, size: 128)) }
            }.value
            guard token == renderToken else { return }
            var map: [String: NSImage] = [:]
            for (p, img) in out { map[p] = NSImage(cgImage: img) }
            icons = map
        }
    }
}

// MARK: - Materials

/// Glass material pills for one app (Clear, Clear Dark, Tinted).
struct MaterialPicker: View {
    @EnvironmentObject var model: AppModel
    let app: AppEntry
    let settings: IconSettings

    var body: some View {
        let current = settings.material ?? .frosted
        VStack(alignment: .leading, spacing: 6) {
            Text("Glass").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(GlassMaterial.allCases) { m in
                    Button { model.setMaterial(app.path, m) } label: { Text(m.label).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassPill(selected: current == m))
                        .help(m.summary)
                }
            }
            if current == .photo {
                HueButton("Change photo…", help: "Pick the photo behind the glass") {
                    if let f = model.choosePhoto() { var s = settings; s.materialPhoto = f; model.update(app.path, s) }
                }
            }
        }
    }
}
