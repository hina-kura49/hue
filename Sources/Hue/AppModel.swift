import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HueCore
import HueWidgets

@MainActor
final class AppModel: ObservableObject {
    @Published var apps: [AppEntry] = []
    @Published var settings: [String: IconSettings] = [:]
    @Published var included: Set<String> = []
    @Published var before: [String: NSImage] = [:]
    @Published var after: [String: NSImage] = [:]
    @Published var selection: String?
    @Published var showSystem = false { didSet { reload() } }
    @Published var search = ""
    @Published var onlyChangeable = false
    @Published var status = L("Pick a theme to preview it on your apps.")
    @Published var busy = false
    @Published var appliedPaths: Set<String> = []
    @Published var lostPaths: Set<String> = []

    // App Management onboarding
    @Published var appManagement: AppManagement.Status = .unknown
    @Published var showOnboarding = false
    private var onboardingDismissed = false

    /// How well each app's glyph separates for the Clear styles (computed in the background).
    @Published var quality: [String: GlassQuality] = [:]
    /// Apps left out of the last Clear-style theme because their glass quality is low.
    @Published var skippedLowQuality: [String] = []
    private var lastTheme: Theme?
    /// The theme previewed in this session (nil until the user picks one), shown as the selected pill.
    @Published var previewedThemeID: String?

    /// Result of the last Apply, shown in the bottom bar with an Undo button.
    struct Feedback: Equatable {
        var message: String
        var undoPaths: [String] = []
        var isError = false
    }
    @Published var feedback: Feedback?

    var applyAvailability: ApplyAvailability {
        ApplyAvailability.evaluate(apps: apps, checked: included, appManagementAllowed: appManagement == .allowed,
                                   helperInstalled: helperInstalled)
    }

    /// Where the first-run guide is: 1 pick a theme, 2 check the previews, 3 apply.
    var guideStep: Int {
        if let f = feedback, !f.isError, included.isEmpty { return 4 }
        if included.isEmpty { return 1 }
        return selection == nil ? 2 : 3
    }
    /// The Hue theme last picked (tints the window and styles the desktop widgets).
    @Published var activeThemeID = UserDefaults.standard.string(forKey: WidgetTheme.activeKey) ?? "clear"

    /// The optional privileged helper (Settings › Permissions). Refreshed when Hue becomes active, because the
    /// user approves it in System Settings. When it is on, system-owned apps change without a password.
    @Published var helperState = PrivilegedHelper.state
    var helperInstalled: Bool { helperState == .installed }

    /// Reads the helper's state again (SMAppService status is cheap to query).
    func refreshPrivilegedHelper() {
        let s = PrivilegedHelper.state
        if s != helperState { helperState = s }
    }

    // Auto re-apply (login item). Off until the user turns it on.
    @Published var autoReapply = LoginItem.isEnabled

    let store = IconStore()
    private(set) var sources: [String: CGImage] = [:]

    // Recipes, photo themes and glass materials (1.2)
    let recipes = RecipeStore.shared
    /// Bumped whenever recipes change, so views that show recipe state refresh.
    @Published var recipeRevision = 0
    @Published var photoThemes: [PhotoTheme] = PhotoThemeStore.shared.all
    /// Live glass score while tuning (path → quality with the tuning being edited).
    @Published var tunedQuality: [String: GlassQuality] = [:]
    /// The sheet on top of the main window (recipes, photo theme, mosaic).
    @Published var activeSheet: HueSheet?
    nonisolated static let previewSize = 256

    var selectedApp: AppEntry? { apps.first { $0.path == selection } }
    var writableApps: [AppEntry] { apps.filter { $0.access == .writable } }
    var protectedCount: Int {
        if let n = env["HUE_DEMO_PROTECTED"].flatMap(Int.init) { return n }
        return apps.filter { $0.access == .protected }.count
    }

    var visibleApps: [AppEntry] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return apps.filter { app in
            (!onlyChangeable || app.access == .writable || app.access.needsAdmin)
                && (q.isEmpty || app.name.localizedCaseInsensitiveContains(q)
                    || (app.bundleID?.localizedCaseInsensitiveContains(q) ?? false))
        }
    }

    func reload() {
        let showSystem = self.showSystem
        busy = true
        Task {
            let found = await Task.detached { AppScanner.scan(includeSystem: showSystem) }.value
            apps = found
            refreshRecords()
            for app in found where settings[app.path] == nil {
                settings[app.path] = store.records[app.path]?.settings ?? .original
            }
            included = included.intersection(found.map(\.path))
            applyDemoFilter()
            checkAppManagement()
            await loadIcons(apps)
            busy = false
            applyDemoEnvironment()
        }
    }

    /// Screenshot/demo hooks (used to make the README images):
    /// HUE_DEMO_APPS=<name,name>, HUE_DEMO_THEME=<theme id>, HUE_DEMO_SELECT=<app name>,
    /// HUE_DEMO_SEARCH=<text>, HUE_DEMO_ONBOARDING=1.
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func applyDemoFilter() {
        // HUE_DEMO_ICON_DIR=<dir>: show the icon images in a folder as apps (fictional sample icons for screenshots).
        if let dir = env["HUE_DEMO_ICON_DIR"] {
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter(SampleIcons.isImagePath).sorted()
            // "Name@bundle.id.png" gives the demo app a bundle ID (so recipes can match it).
            apps = files.map { f in
                let base = (f as NSString).deletingPathExtension
                let parts = base.split(separator: "@", maxSplits: 1).map(String.init)
                return AppEntry(path: (dir as NSString).appendingPathComponent(f), name: parts[0],
                                bundleID: parts.count > 1 ? parts[1] : nil, access: .writable, isAppStore: false)
            }
            for a in apps where settings[a.path] == nil { settings[a.path] = .original }
            return
        }
        guard let names = env["HUE_DEMO_APPS"] else { return }
        let keep = Set(names.split(separator: ",").map(String.init))
        apps = apps.filter { keep.contains($0.name) }
    }

    private func applyDemoEnvironment() {
        if env["HUE_DEMO_ALL"] != nil { included = Set(apps.filter { $0.access.isChangeable }.map(\.path)) }
        if let id = env["HUE_DEMO_THEME"], let theme = Theme.named(id) { applyTheme(theme) }
        if let name = env["HUE_DEMO_SELECT"] { selection = apps.first { $0.name == name }?.path }
        if let q = env["HUE_DEMO_SEARCH"] { search = q }
        if env["HUE_DEMO_ONBOARDING"] != nil { showOnboarding = true }
        // HUE_DEMO_MATERIAL=<material>: "Make everything glass" with that material (photo: HUE_DEMO_PHOTO).
        if let m = env["HUE_DEMO_MATERIAL"].flatMap(GlassMaterial.init(rawValue:)) {
            makeEverythingGlass(m, photo: m == .photo ? env["HUE_DEMO_PHOTO"].flatMap { demoPhoto($0, model: self) } : nil)
        }
        // HUE_DEMO_MOSAIC=<photo>: a photo mosaic across the listed apps.
        if let m = env["HUE_DEMO_MOSAIC"], let file = demoPhoto(m, model: self) {
            applyMosaic(photo: file, ordered: apps.filter { $0.access.isChangeable }.map(\.path))
        }
        // HUE_DEMO_PHOTO_THEME=<photo>: save a photo theme and preview it (HUE_DEMO_VARIANT picks the look).
        if let m = env["HUE_DEMO_PHOTO_THEME"], let file = demoPhoto(m, model: self), let img = CustomImageStore.shared.image(named: file) {
            let t = PhotoTheme.make(name: env["HUE_DEMO_PHOTO_NAME"] ?? "Dusk", palette: Palette.extract(img, count: 5), photoFile: file)
            savePhotoTheme(t)
            applyTheme(t.theme(env["HUE_DEMO_VARIANT"].flatMap(PhotoTheme.Variant.init(rawValue:)) ?? .clearTinted))
        }
        if let sheet = env["HUE_DEMO_SHEET"].flatMap(HueSheet.init(rawValue:)) { activeSheet = sheet }
        // HUE_DEMO_FEEDBACK=<n>: show the "n apps changed · Undo" bar as after an Apply.
        if let n = env["HUE_DEMO_FEEDBACK"].flatMap(Int.init) {
            included = []
            feedback = Feedback(message: L("\(n) apps changed"), undoPaths: Array(apps.prefix(n).map(\.path)))
            status = summary(.applied, ok: n, failures: [:])
        }
    }

    func refreshRecords() {
        store.load()
        appliedPaths = Set(store.records.keys)
        lostPaths = Set(IconApplier.needsReapply(store: store))
    }

    // MARK: App Management

    /// Probes App Management with a harmless test write and shows the onboarding sheet when it blocks Hue.
    func checkAppManagement() {
        let list = apps
        if env["HUE_DEMO_APPS"] != nil || env["HUE_DEMO_ICON_DIR"] != nil {  // Screenshots: never probe, just show the requested state.
            appManagement = env["HUE_DEMO_ONBOARDING"] != nil ? .denied : .allowed
            return
        }
        Task {
            let previous = appManagement
            let s = await Task.detached { AppManagement.status(of: list) }.value
            appManagement = s
            if s == .denied && protectedCount > 0 && !onboardingDismissed && env["HUE_DEMO_APPS"] == nil {
                showOnboarding = true
            }
            if s == .allowed {
                if env["HUE_DEMO_ONBOARDING"] == nil { showOnboarding = false }
                // Permission was just granted: protected apps are writable now, so rescan.
                if previous == .denied { reload() }
            }
        }
    }

    func dismissOnboarding() {
        onboardingDismissed = true
        showOnboarding = false
    }

    func openAppManagementSettings() {
        AppManagement.openSettings()
    }

    /// Called when Hue becomes active again (e.g. back from System Settings).
    func didBecomeActive() {
        refreshRecords()
        autoReapply = LoginItem.isEnabled
        refreshPrivilegedHelper()
        if !apps.isEmpty { checkAppManagement() }
    }

    // MARK: Previews

    private func loadIcons(_ list: [AppEntry]) async {
        let store = self.store
        for app in list where sources[app.path] == nil {
            // Before = the pre-Hue original, so previews compare against the real starting point.
            let src = IconApplier.sourceIcon(for: app.path, store: store, size: Self.previewSize)
            sources[app.path] = src
            before[app.path] = NSImage(cgImage: src)
        }
        await renderPreviews(list.map(\.path))
        await assessQuality(list.map(\.path))
    }

    /// Scores glyph separation for each app (small and fast; runs in parallel off the main thread).
    func assessQuality(_ paths: [String]) async {
        // Apps with a recipe are scored with the recipe's tuning (recipes raise the score).
        let jobs = paths.compactMap { p in sources[p].map { (p, $0, recipeTuning(p, .clear)) } }.filter { quality[$0.0] == nil }
        guard !jobs.isEmpty else { return }
        let results = await Task.detached(priority: .utility) {
            nonisolated(unsafe) let out = UnsafeMutableBufferPointer<GlassQuality?>.allocate(capacity: jobs.count)
            out.initialize(repeating: nil)
            defer { out.deallocate() }
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in out[i] = GlassQuality.assess(jobs[i].1, tuning: jobs[i].2) }
            return jobs.indices.compactMap { i in out[i].map { (jobs[i].0, $0) } }
        }.value
        for (p, q) in results { quality[p] = q }
    }

    /// Low quality for the style the app is set to (only the see-through styles care).
    func lowQualityWarning(_ path: String) -> GlassQuality? {
        guard let s = settings[path], GlassQuality.matters(for: s.style), s.custom == nil,
              let q = tunedQuality[path] ?? quality[path], q.isLow else { return nil }
        return q
    }

    func renderPreviews(_ paths: [String]) async {
        let jobs = paths.compactMap { p in sources[p].map { (p, $0, settings[p] ?? .original) } }
        let results = await Task.detached(priority: .userInitiated) {
            // In parallel: Apple-rendered styles spend most of their time waiting on ictool.
            _ = IconComposer.tool  // Look the tool up once before the threads fan out.
            nonisolated(unsafe) let out = UnsafeMutableBufferPointer<CGImage?>.allocate(capacity: jobs.count)
            out.initialize(repeating: nil)
            defer { out.deallocate() }
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
                out[i] = IconRenderer.render(jobs[i].1, settings: jobs[i].2, size: AppModel.previewSize)
            }
            return jobs.indices.compactMap { i in out[i].map { (jobs[i].0, $0) } }
        }.value
        for (p, img) in results { after[p] = NSImage(cgImage: img) }
    }

    /// Use Apple's Icon Composer for the Liquid Glass styles when it is installed.
    @Published var useIconComposer = IconRenderer.engine == .apple

    func setUseIconComposer(_ on: Bool) {
        useIconComposer = on
        UserDefaults.standard.set(on, forKey: IconRenderer.enginePreferenceKey)
        IconRenderer.engine = on ? .apple : .hue
        let liquid = settings.filter { [.clear, .clearDark, .tinted, .dark].contains($0.value.style) }.map(\.key)
        Task { await renderPreviews(liquid) }
    }

    func update(_ path: String, _ s: IconSettings) {
        var s = s
        // Switching style picks up the recipe's tuning for the new style.
        if let old = settings[path], old.style != s.style, old.tuning == recipeTuning(path, old.style) {
            s.tuning = recipeTuning(path, s.style)
        }
        settings[path] = s
        included.insert(path)
        Task { await renderPreviews([path]) }
    }

    /// Previews a theme on the checked apps (or all writable apps). Clear-style themes skip apps whose glyph
    /// can't be separated cleanly, unless `force` is set; imported images are kept.
    func applyTheme(_ theme: Theme, force: Bool = false) {
        var targets = included.isEmpty ? writableApps.map(\.path) : Array(included)
        targets += skippedLowQuality.filter { !targets.contains($0) }  // Apps skipped by the previous Clear theme stay in the set.
        var skipped: [String] = []
        var changed: [String] = []
        for p in targets {
            guard let src = sources[p] else { continue }
            var s = withRecipe(theme.make(src), p)
            s.custom = settings[p]?.custom
            if !force, GlassQuality.matters(for: s.style), s.custom == nil, quality[p]?.isLow == true {
                skipped.append(p); continue
            }
            settings[p] = s
            changed.append(p)
        }
        included = Set(changed)
        skippedLowQuality = skipped
        lastTheme = theme
        previewedThemeID = theme.id
        feedback = nil
        UserDefaults.standard.set(theme.id, forKey: WidgetTheme.activeKey)
        activeThemeID = theme.id
        NotificationCenter.default.post(name: .hueActiveThemeChanged, object: nil)
        status = L("Previewing \(theme.name).") + " " + L("\(changed.count) apps will change when you press Apply.")
            + (skipped.isEmpty ? "" : " " + L("Left out \(skipped.count) that may not look good."))
        Task { await renderPreviews(changed) }
    }

    /// Adds the apps skipped for low glass quality to the last theme anyway.
    func includeSkipped() {
        guard let theme = lastTheme else { return }
        let paths = skippedLowQuality
        for p in paths { if let src = sources[p] { var s = withRecipe(theme.make(src), p); s.custom = settings[p]?.custom; settings[p] = s } }
        included.formUnion(paths)
        skippedLowQuality = []
        status = L("Added \(paths.count) apps anyway. Check their previews before you apply.")
        Task { await renderPreviews(paths) }
    }

    // MARK: Imported images

    /// Copies an image into Hue's folder and uses it for the app (keeping the current style).
    func importImage(_ url: URL, for path: String) {
        do {
            let name = try CustomImageStore.shared.importImage(at: url)
            var s = settings[path] ?? .original
            s.custom = CustomIcon(file: name, mode: s.style.usesPlate ? .glyph : .fit, padding: s.custom?.padding ?? 0.12)
            update(path, s)
            status = L("Using “\(url.lastPathComponent)” for \(apps.first { $0.path == path }?.name ?? L("this app")). Press Apply to write it.")
        } catch {
            status = error.localizedDescription
        }
    }

    func chooseImage(for path: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = CustomImageStore.importTypes
        panel.message = L("Choose an image you own or may use (PNG, JPEG, HEIC, SVG or ICNS).")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importImage(url, for: path)
    }

    func setCustom(_ path: String, _ custom: CustomIcon?) {
        var s = settings[path] ?? .original
        s.custom = custom
        update(path, s)
    }

    func toggleIncluded(_ path: String) {
        if included.contains(path) { included.remove(path) } else { included.insert(path) }
    }

    // MARK: Writing icons

    func apply(_ paths: [String]) {
        let targets = apps.filter { paths.contains($0.path) && $0.access.isChangeable
            && !($0.access == .protected && appManagement == .denied) }
        guard !targets.isEmpty else {
            if apps.contains(where: { paths.contains($0.path) && $0.access == .protected }) { showOnboarding = true }
            return
        }
        busy = true
        feedback = nil
        status = L("Changing \(targets.count) icons…")
        // Let the spinner draw before the (synchronous) write, which may show the macOS password prompt.
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            finishApply(targets)
        }
    }

    private func finishApply(_ targets: [AppEntry]) {
        let wasApplied = appliedPaths
        let result = IconApplier.apply(targets.map { ($0, settings[$0.path] ?? .original) }, store: store,
                                       admin: IconApplier.systemAdmin)
        refreshRecords()
        busy = false
        let ok = targets.count - result.failures.count
        status = summary(.applied, ok: ok, failures: result.failures)
        // Undo puts back the original icon of apps that had none of Hue's icons before this Apply.
        let undo = targets.map(\.path).filter { result.failures[$0] == nil && !wasApplied.contains($0) }
        feedback = Feedback(message: result.failures.isEmpty ? L("\(ok) apps changed")
                                     : L("\(ok) changed · \(result.failures.count) failed"),
                            undoPaths: undo, isError: !result.failures.isEmpty)
        if result.failures.isEmpty { included.subtract(targets.map(\.path)) }
        let blocked = result.failures.values.contains { if case HueError.setIconFailed = $0 { return true }; return false }
        if blocked {
            onboardingDismissed = false
            checkAppManagement()
        }
    }

    func restore(_ path: String) {
        let failures = IconApplier.restore([path], store: store, admin: IconApplier.systemAdmin)
        if failures.isEmpty { settings[path] = .original }
        status = summary(.restored, ok: failures.isEmpty ? 1 : 0, failures: failures)
        refreshRecords()
        Task { await renderPreviews([path]) }
    }

    /// Undo for the last Apply.
    func undoLastApply() {
        guard let paths = feedback?.undoPaths, !paths.isEmpty else { return }
        let failures = IconApplier.restore(paths, store: store, admin: IconApplier.systemAdmin)
        for p in paths where failures[p] == nil { settings[p] = .original }
        refreshRecords()
        feedback = Feedback(message: failures.isEmpty ? L("Undone. Original icons are back.") : L("Undo failed for \(failures.count) apps"),
                            isError: !failures.isEmpty)
        status = summary(.restored, ok: paths.count - failures.count, failures: failures)
        Task { await renderPreviews(paths) }
    }

    func restoreAll() {
        let paths = Array(store.records.keys)
        let failures = IconApplier.restoreAll(store: store, admin: IconApplier.systemAdmin)
        for p in paths where failures[p] == nil { settings[p] = .original }
        refreshRecords()
        status = summary(.restored, ok: paths.count - failures.count, failures: failures)
        feedback = Feedback(message: failures.isEmpty ? L("All \(paths.count) original icons are back") : L("\(failures.count) could not be restored"),
                            isError: !failures.isEmpty)
        previewedThemeID = nil
        included = []
        Task { await renderPreviews(paths) }
    }

    func reapplyAll() {
        let r = IconApplier.reapplyAll(store: store, admin: IconApplier.systemAdmin)
        refreshRecords()
        status = summary(.reapplied, ok: r.succeeded, failures: r.failures)
    }

    enum SummaryKind { case applied, restored, reapplied }

    private func summary(_ kind: SummaryKind, ok: Int, failures: [String: Error]) -> String {
        let n = max(0, ok)
        let base = switch kind {
        case .applied: L("Applied \(n) icons.")
        case .restored: L("Restored \(n) icons.")
        case .reapplied: L("Re-applied \(n) icons.")
        }
        guard !failures.isEmpty else {
            return base + (kind == .applied ? " " + L("If the Dock still shows old icons, use Restart Dock.") : "")
        }
        let names = failures.sorted { $0.key < $1.key }.prefix(3)
            .map { "\(($0.key as NSString).lastPathComponent): \($0.value.localizedDescription)" }
        return base + " " + L("Failed \(failures.count): \(names.joined(separator: "; "))")
    }

    func restartDock() {
        IconApplier.restartDock()
        status = L("Dock restarted.")
    }

    // MARK: Auto re-apply

    func setAutoReapply(_ on: Bool) {
        if on {
            guard let exe = Bundle.main.executablePath else { return }
            do {
                try LoginItem.enable(executable: exe)
                status = L("Hue will re-apply your icons after app updates. Look for the palette in the menu bar.")
            } catch {
                status = L("Could not turn on auto re-apply: \(error.localizedDescription)")
            }
        } else {
            LoginItem.disable()
            status = L("Auto re-apply is off.")
        }
        autoReapply = LoginItem.isEnabled
    }

    // MARK: Theme files

    func exportTheme() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = L("My Hue theme") + ".json"
        panel.message = L("Images you imported are included in the theme file; app icons themselves are not. Share only images you own.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let theme = ThemeFile.make(name: url.deletingPathExtension().lastPathComponent, apps: apps, settings: settings)
        do {
            try theme.encoded().write(to: url, options: .atomic)
            status = L("Exported “\(url.lastPathComponent)” (apps: \(theme.apps.count)).")
        } catch {
            status = L("Export failed: \(error.localizedDescription)")
        }
    }

    func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var theme = try ThemeFile.decode(Data(contentsOf: url))
            theme.importImages()
            let (matched, missing) = theme.match(apps)
            for (p, s) in matched { settings[p] = s }
            included = Set(matched.keys)
            status = L("Imported “\(theme.name)”. Apps previewed: \(matched.count).")
                + (missing.isEmpty ? "" : " " + L("Not installed: \(missing.count)."))
                + " " + L("Press Apply to write the icons.")
            Task { await renderPreviews(Array(matched.keys)) }
        } catch {
            status = error.localizedDescription
        }
    }
}
