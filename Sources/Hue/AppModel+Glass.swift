import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HueCore
import HueWidgets

// Recipes, photo themes, mosaics and glass materials.
extension AppModel {

    // MARK: Recipes

    func app(_ path: String) -> AppEntry? { apps.first { $0.path == path } }

    /// The recipe Hue applies to this app (installed and not turned off).
    func recipe(for path: String) -> Recipe? { recipes.activeRecipe(for: app(path)?.bundleID) }

    func recipeTuning(_ path: String, _ style: IconStyle) -> GlyphTuning? {
        recipe(for: path).map { $0.tuning(for: style) }.flatMap { $0.isDefault ? nil : $0 }
    }

    /// Adds the app's recipe (tuning and the style's tweaks) to settings made by a theme.
    func withRecipe(_ settings: IconSettings, _ path: String) -> IconSettings {
        var s = settings
        guard let r = recipe(for: path) else { return s }
        s.tuning = recipeTuning(path, s.style)
        if let t = r.tweak(for: s.style) {
            if let c = t.color { s.primary = RGBA(hex: c) }
            if let m = t.material, s.material == nil || s.material == .frosted, GlassMaterial.supports(s.style) { s.material = m }
        }
        return s
    }

    /// Re-applies recipes after one was installed, updated, removed or turned on/off.
    func recipesChanged(bundleIDs: Set<String>? = nil) {
        recipeRevision += 1
        let paths = apps.filter { a in bundleIDs.map { ids in a.bundleID.map(ids.contains) ?? false } ?? true }.map(\.path)
        for p in paths {
            guard var s = settings[p] else { continue }
            s.tuning = recipeTuning(p, s.style)
            if let r = recipe(for: p), let c = r.tweak(for: s.style)?.color { s.primary = RGBA(hex: c) }
            settings[p] = s
            quality[p] = nil
            tunedQuality[p] = nil
        }
        Task {
            await renderPreviews(paths)
            await assessQuality(paths)
        }
    }

    func setRecipeEnabled(_ path: String, _ on: Bool) {
        guard let id = app(path)?.bundleID else { return }
        recipes.setDisabled(id, !on)
        recipesChanged(bundleIDs: [id])
        status = on ? String(localized: "Using the recipe for \(app(path)?.name ?? id).")
                    : String(localized: "Recipe turned off for \(app(path)?.name ?? id). Hue separates the glyph automatically.")
    }

    /// Live tuning from the Tune panel.
    func setTuning(_ path: String, _ tuning: GlyphTuning?) {
        guard var s = settings[path] else { return }
        s.tuning = tuning?.isDefault == true ? nil : tuning
        settings[path] = s
        included.insert(path)
        let src = sources[path]
        let t = s.tuning
        Task {
            await renderPreviews([path])
            guard let src else { return }
            let q = await Task.detached(priority: .userInitiated) { GlassQuality.assess(src, tuning: t) }.value
            tunedQuality[path] = q
        }
    }

    /// A recipe made from this app's current settings.
    func makeRecipe(_ path: String) -> Recipe? {
        guard let a = app(path), let id = a.bundleID, let s = settings[path] else { return nil }
        let existing = recipes.installedRecipe(for: id)
        var styles = existing?.styles
        if s.style != .original, GlassMaterial.supports(s.style) || s.style == .tint, s.primary != .white {
            var t = styles?[s.style.rawValue] ?? Recipe.StyleTweak()
            if [.tinted, .clearDark, .tint, .glass].contains(s.style) { t.color = s.primary.hex.uppercased() }
            styles = (styles ?? [:]).merging([s.style.rawValue: t]) { $1 }
        }
        return Recipe(bundleID: id, name: a.name, author: existing?.author ?? NSFullUserName(), notes: existing?.notes,
                      minHueVersion: "1.1.0", revision: (existing?.revision ?? 0) + 1, glyph: s.tuning,
                      recommended: Recipe.Recommended(style: s.style == .original ? nil : s.style,
                                                      material: (s.material ?? .frosted) == .frosted || s.material == .photo ? nil : s.material),
                      styles: styles?.isEmpty == true ? nil : styles)
    }

    /// Installs the current tuning as this Mac's recipe for the app.
    func saveRecipe(_ path: String) {
        guard let r = makeRecipe(path) else { status = String(localized: "This app has no bundle ID, so it can't have a recipe."); return }
        do {
            try recipes.install(r.encoded(), origin: "local")
            recipesChanged(bundleIDs: [r.bundleID])
            status = String(localized: "Saved a recipe for \(r.name ?? r.bundleID). Hue uses it whenever you style this app.")
        } catch { status = error.localizedDescription }
    }

    func exportRecipe(_ path: String) {
        guard let r = makeRecipe(path), let data = try? r.encoded() else {
            status = String(localized: "This app has no bundle ID, so it can't have a recipe."); return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(r.bundleID).json"
        panel.message = String(localized: "A recipe holds only numbers, colors and text — no icons or images. Share it in the Hue recipes catalog.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            status = String(localized: "Exported the recipe to \(url.lastPathComponent).")
        } catch { status = error.localizedDescription }
    }

    func importRecipeFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var names: [String] = [], errors: [String] = []
        var ids = Set<String>()
        for url in panel.urls {
            do {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= Recipe.maxBytes else { throw RecipeCatalog.FetchError.tooLarge }
                let r = try recipes.install(Data(contentsOf: url), origin: "file")
                names.append(r.name ?? r.bundleID); ids.insert(r.bundleID)
            } catch { errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        if !ids.isEmpty { recipesChanged(bundleIDs: ids) }
        status = (names.isEmpty ? "" : String(localized: "Installed recipes: \(names.joined(separator: ", ")). "))
            + errors.joined(separator: " ")
    }

    func importRecipe(from string: String) async {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespaces)), RecipeCatalog.isAllowed(url), !url.isFileURL else {
            status = RecipeCatalog.FetchError.badURL.localizedDescription; return
        }
        do {
            let data = try await RecipeCatalog.download(url, maxBytes: Recipe.maxBytes)
            let r = try recipes.install(data, origin: "url")
            recipesChanged(bundleIDs: [r.bundleID])
            status = String(localized: "Installed the recipe for \(r.name ?? r.bundleID).")
        } catch { status = error.localizedDescription }
    }

    // MARK: Photo themes

    func reloadPhotoThemes() { photoThemes = PhotoThemeStore.shared.all }

    func savePhotoTheme(_ theme: PhotoTheme) {
        do {
            try PhotoThemeStore.shared.save(theme)
            reloadPhotoThemes()
        } catch { status = error.localizedDescription }
    }

    func deletePhotoTheme(_ theme: PhotoTheme) {
        PhotoThemeStore.shared.remove(theme.id)
        reloadPhotoThemes()
    }

    func exportPhotoTheme(_ theme: PhotoTheme, includePhoto: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(theme.name).hue-photo-theme.json"
        panel.message = includePhoto ? String(localized: "The file includes your photo. Share it only if you may share the picture.")
                                     : String(localized: "The file includes only the colors, not the photo.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try theme.exported(includePhoto: includePhoto).write(to: url, options: .atomic)
            status = String(localized: "Exported “\(theme.name)” to \(url.lastPathComponent).")
        } catch { status = error.localizedDescription }
    }

    func importPhotoTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= PhotoTheme.maxPhotoBytes * 2 else { throw PhotoTheme.FileError.tooLarge }
            let t = try PhotoThemeStore.shared.importFile(Data(contentsOf: url))
            reloadPhotoThemes()
            status = String(localized: "Imported the photo theme “\(t.name)”. Pick it under Theme › Photo.")
        } catch { status = error.localizedDescription }
    }

    // MARK: Mosaic

    /// Previews one photo sliced across `ordered` apps (white glass glyphs on the photo).
    func applyMosaic(photo file: String, ordered: [String]) {
        let all = Mosaic.settings(photo: file, count: ordered.count)
        for (p, s) in zip(ordered, all) {
            var s = s
            s.tuning = recipeTuning(p, .clear)
            s.custom = settings[p]?.custom
            settings[p] = s
        }
        included = Set(ordered)
        skippedLowQuality = []
        previewedThemeID = nil
        feedback = nil
        status = String(localized: "Previewing a photo mosaic on \(ordered.count) apps. Nothing is changed until you press Apply.")
        Task { await renderPreviews(ordered) }
    }

    /// Apps Hue can change, in a useful order: Dock order first (read-only), then alphabetical.
    func mosaicCandidates() -> (inDock: [AppEntry], rest: [AppEntry]) {
        let changeable = apps.filter { $0.access.isChangeable }
        return DockOrder.order(changeable, tiles: DockOrder.read())
    }

    // MARK: Materials

    /// One click: the chosen material on every app Hue can change, skipping low-quality ones (as Clear does).
    func makeEverythingGlass(_ material: GlassMaterial, photo: String? = nil) {
        if material == .photo && photo == nil {
            guard let file = choosePhoto() else { return }
            return makeEverythingGlass(material, photo: file)
        }
        included = Set(apps.filter { $0.access.isChangeable && !($0.access == .protected && appManagement == .denied) }.map(\.path))
        skippedLowQuality = []
        applyTheme(Theme.glass(material, photo: photo))
    }

    /// Lets the user pick a photo and stores a copy (larger than icon images, for mosaics and photo glass).
    func choosePhoto() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = CustomImageStore.importTypes
        panel.message = String(localized: "Choose a photo you own or may use.")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return storePhoto(url)
    }

    func storePhoto(_ url: URL) -> String? {
        do { return try CustomImageStore.shared.importImage(at: url, maxPixels: Mosaic.maxPhotoPixels) } catch {
            status = error.localizedDescription; return nil
        }
    }

    func setMaterial(_ path: String, _ material: GlassMaterial) {
        guard var s = settings[path] else { return }
        if material == .photo && s.materialPhoto == nil {
            guard let file = choosePhoto() else { return }
            s.materialPhoto = file
        }
        s.material = material == .frosted ? nil : material
        update(path, s)
    }
}
