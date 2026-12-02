import SwiftUI
import UniformTypeIdentifiers
import HueCore
import HueWidgets

/// Hue › Desktop Widgets: add widgets from a gallery, edit their options, size and theme, set up the lock screen
/// and manage custom data sources.
struct WidgetsView: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @State private var selection: UUID?
    @State private var pane: Pane = .gallery
    @State private var confirmRemove: UUID?
    @State private var toast: String?

    enum Pane: Hashable { case gallery, widget, lockScreen, sources }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { pane == .widget ? selection : nil },
                                    set: { selection = $0; if $0 != nil { pane = .widget } })) {
                Section("On your desktop") {
                    ForEach(manager.board.widgets) { inst in
                        let module = manager.registry.widget(inst.kind)
                        Label(listTitle(inst, module), systemImage: module?.symbol ?? "questionmark.square")
                            .tag(inst.id)
                            .contextMenu { Button("Remove…") { confirmRemove = inst.id } }
                    }
                    if manager.board.widgets.isEmpty {
                        Text("Nothing yet").foregroundStyle(.secondary).font(.callout)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationSplitViewColumnWidth(min: 220, ideal: 250)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    HueButton(kind: .prominent, help: L("Open the widget gallery")) {
                        pane = .gallery
                    } label: { Label("Add Widget", systemImage: "plus") }
                    Spacer()
                    HueButton(unavailable: pane == .widget && selection != nil ? nil : L("Select a widget in the list first."),
                              help: L("Remove the selected widget from your desktop")) {
                        confirmRemove = selection
                    } label: { Image(systemName: "minus").accessibilityLabel("Remove widget") }
                }
                .padding(10)
            }
        } detail: {
            Group {
                switch pane {
                case .sources: CommandSourcesView()
                case .lockScreen: LockScreenView()
                case .widget:
                    if let sel = selection, let inst = manager.board.widgets.first(where: { $0.id == sel }),
                       let module = manager.registry.widget(inst.kind) {
                        WidgetDetailView(instance: inst, module: module, remove: { confirmRemove = inst.id }).id(inst.id)
                    } else {
                        WidgetGallery(add: add)
                    }
                case .gallery: WidgetGallery(add: add)
                }
            }
            .scrollContentBackground(.hidden)
            .onDrop(of: [.fileURL], isTargeted: nil, perform: dropApps)
            .safeAreaInset(edge: .top, spacing: 0) { boardBar.glassSurface(cornerRadius: 16).padding(.horizontal, 12).padding(.top, 8) }
            .overlay(alignment: .bottom) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.semibold)).foregroundStyle(.green)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassSurface(cornerRadius: 14)
                        .padding(14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .environment(\.hueAccent, WidgetTheme.named(WidgetTheme.activeID).accent)
        .background(HueWindowBackground(themeID: WidgetTheme.activeID))
        .background(TransparentWindow())
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if env["HUE_DEMO_WIDGETS_WINDOW"] != nil, let first = manager.board.widgets.first?.id { selection = first; pane = .widget }
            // Screenshots: HUE_DEMO_WIDGETS_PANE=lockscreen|sources|gallery opens that pane.
            switch env["HUE_DEMO_WIDGETS_PANE"] {
            case "lockscreen": pane = .lockScreen
            case "sources": pane = .sources
            case "gallery": pane = .gallery
            default: break
            }
        }
        .alert("Widgets", isPresented: Binding(get: { manager.lastMessage != nil }, set: { if !$0 { manager.lastMessage = nil } })) {
            Button("OK") { manager.lastMessage = nil }
        } message: { Text(manager.lastMessage ?? "") }
        .confirmationDialog("Remove this widget from your desktop?", isPresented: Binding(get: { confirmRemove != nil },
                                                                                        set: { if !$0 { confirmRemove = nil } })) {
            Button("Remove", role: .destructive) {
                if let id = confirmRemove { manager.remove(id); if selection == id { selection = nil; pane = .gallery } }
                confirmRemove = nil
            }
            Button("Cancel", role: .cancel) { confirmRemove = nil }
        } message: { Text("Its settings are deleted. You can add it again from the gallery.") }
        .onDisappear { manager.editing = false }
    }

    /// "Clock · Small", or the app's name for an app icon.
    private func listTitle(_ inst: WidgetInstance, _ module: AnyHueWidget?) -> String {
        if inst.kind == AppIconWidget.kind, case let o = AppIconOptions(inst.options), !o.app.isEmpty {
            return (module?.name ?? inst.kind) + " · " + LauncherApps.name(o.app)
        }
        return (module?.name ?? inst.kind) + " · " + inst.size.label
    }

    /// Apps dropped from Finder or the Dock on this window become app icons on the desktop.
    private func dropApps(_ providers: [NSItemProvider]) -> Bool {
        Task { @MainActor in
            let apps = await AppDrop.apps(from: providers)
            let added = manager.addAppIcons(apps)
            guard let last = added.last else { return }
            selection = last.id
            pane = .widget
            show(L("Added \(apps.map(LauncherApps.name).formatted(.list(type: .and))) to your desktop"))
        }
        return true
    }

    private func add(_ kinds: [String]) {
        Task {
            var last: WidgetInstance?
            for k in kinds { if let i = await manager.add(k) { last = i } }
            guard let last else { return }
            selection = last.id
            pane = .widget
            let names = kinds.compactMap { manager.registry.widget($0)?.name }
            show(L("Added \(names.formatted(.list(type: .and))) to your desktop"))
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { if toast == message { toast = nil } }
        }
    }

    private var boardBar: some View {
        HStack(spacing: 12) {
            Toggle("Show on desktop", isOn: Binding(get: { manager.board.visible }, set: { manager.setVisible($0) }))
                .help("Turn all desktop widgets on or off")
            Toggle("Move widgets", isOn: $manager.editing)
                .help("Widgets you can click can be dragged on the desktop at any time. This mode also moves widgets that let clicks pass through, snapping them to the grid. Positions are saved for each display.")
            if manager.editing {
                Picker("Grid", selection: Binding(get: { manager.board.grid }, set: { manager.setGrid($0) })) {
                    Text(verbatim: "10 pt").tag(10.0); Text(verbatim: "20 pt").tag(20.0); Text(verbatim: "40 pt").tag(40.0)
                }
                .fixedSize()
            }
            Toggle("Clicks pass through", isOn: Binding(get: { manager.board.clickThrough }, set: { manager.setClickThrough($0) }))
                .help("On: widgets sit below the desktop icons and ignore the mouse. Off: they sit above the icons and can be clicked.")
            Spacer()
            HueButton(kind: pane == .lockScreen ? .selected : .normal, help: L("Show your widgets on the lock screen (screen saver)")) {
                pane = .lockScreen
            } label: { Label("Lock Screen", systemImage: "lock.display") }
            HueButton(kind: pane == .sources ? .selected : .normal, help: L("Widgets that show numbers from your own command or URL")) {
                pane = .sources
            } label: { Label("Custom data", systemImage: "terminal") }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .fixedSize()
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

/// The widget gallery: live previews with sample data; one click puts a widget on the desktop.
struct WidgetGallery: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let add: ([String]) -> Void
    private static let wallpaper = WidgetComposer.neutralWallpaper(size: CGSize(width: 400, height: 300), scale: 1)

    /// One-click starting sets.
    static var presets: [(name: String, symbol: String, kinds: [String])] {
        [(L("Clock + Weather"), "clock", ["clock", "weather"]),
         (L("Clock, Weather + System"), "square.grid.2x2", ["clock", "weather", "system"])]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(manager.board.widgets.isEmpty ? L("Add your first widget") : L("Add a widget")).font(.title2.bold())
                    Text("Click a widget to put it on your desktop. Then drag it where you like; if clicks pass through it, turn on “Move widgets” first.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Text("Quick start").font(.headline)
                    ForEach(Self.presets, id: \.name) { p in
                        HueButton(help: L("Adds \(p.kinds.count) widgets at once")) { add(p.kinds) } label: {
                            Label(p.name, systemImage: p.symbol)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(manager.registry.widgets) { w in card(w) }
                }
            }
            .padding(18)
        }
    }

    private func card(_ w: AnyHueWidget) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            preview(w)
                .frame(maxWidth: .infinity, minHeight: 128)
                .background(Image(decorative: Self.wallpaper, scale: 1).resizable().clipShape(RoundedRectangle(cornerRadius: 12)))
            HStack {
                Label(w.name, systemImage: w.symbol).font(.headline)
                Spacer()
                HueButton(L("Add"), kind: .prominent, help: L("Put \(w.name) on your desktop")) { add([w.id]) }
            }
            Text(w.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .glassSurface(cornerRadius: 16)
        .contentShape(Rectangle())
        .onTapGesture { add([w.id]) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(w.name)
    }

    /// A new instance for the gallery card; the launcher shows a sample set on its glass panel.
    private func galleryInstance(_ w: AnyHueWidget) -> WidgetInstance? {
        guard var inst = manager.registry.makeInstance(w.id) else { return nil }
        if w.id == LauncherWidget.kind {
            inst.options[LauncherLook.optionKey] = LauncherLook.glass.rawValue
            inst.customSize = LauncherGeometry(set: LauncherWidget.sampleSet, look: .glass).size
        }
        if w.id == AppIconWidget.kind { inst.customSize = AppIconGeometry(AppIconOptions(inst.options)).size }
        return inst
    }

    @ViewBuilder private func preview(_ w: AnyHueWidget) -> some View {
        if let inst = galleryInstance(w) {
            let ctx = manager.context(for: inst, sample: true)
            let size = inst.points
            let k = min(1, 200 / size.width, 112 / size.height)
            WidgetPanel(module: w, context: ctx, value: w.sample(ctx))
                .environment(\.widgetBackdrop, .image(Self.wallpaper))
                .scaleEffect(k)
                .frame(width: size.width * k, height: size.height * k)
                .padding(8)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Settings for one widget instance, generated from the module's schema.
struct WidgetDetailView: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let instance: WidgetInstance
    let module: AnyHueWidget
    var remove: () -> Void = {}

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    WidgetPreview(instance: instance, module: module)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(module.name).font(.title3.bold())
                        Text(module.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if instance.kind == LauncherWidget.kind {
                Section(L("Launcher")) {
                    Picker(L("Apps from"), selection: Binding(get: { instance.options[LauncherWidget.setKey] ?? "" },
                                                            set: { var n = instance; n.options[LauncherWidget.setKey] = $0; manager.update(n) })) {
                        ForEach(manager.board.launchers) { Text($0.name.isEmpty ? L("Untitled") : $0.name).tag($0.id.uuidString) }
                    }
                    Button(L("Edit Launcher…")) {
                        AppDelegate.openLauncher(instance.options[LauncherWidget.setKey].flatMap(UUID.init(uuidString:)))
                    }
                }
            }
            if instance.kind == AppIconWidget.kind {
                AppIconSettings(instance: instance)
            } else {
                Section("Look") {
                    if module.sizes.count > 1 {
                        Picker("Size", selection: binding(\.size)) {
                            ForEach(module.sizes) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Theme", selection: binding(\.themeOverride)) {
                        Text("Follow Hue theme (\(WidgetTheme.named(WidgetTheme.activeID).name))").tag(String?.none)
                        ForEach(WidgetTheme.choices, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    }
                    ImageField(label: L("Background picture"), value: instance.background) { name in
                        var n = instance; n.background = name; manager.update(n)
                    }
                }
            }
            if !module.fields.isEmpty {
                Section("Options") {
                    ForEach(module.fields) { field in FieldEditor(field: field, instance: instance) }
                }
            }
            Section {
                LockVisibilityPicker(instance: instance)
            } header: {
                Text("Lock screen")
            } footer: {
                Text("Hue's screen saver can be seen by anyone at your locked Mac. “Redacted” shows only the widget's name and a summary such as “3 events today”; “Hide” keeps its data out of the screen saver's files.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Remove widget…", role: .destructive) { remove() }
            }
        }
        .formStyle(.grouped)
    }

    private func binding<T>(_ key: WritableKeyPath<WidgetInstance, T>) -> Binding<T> {
        Binding(get: { instance[keyPath: key] }, set: { var n = instance; n[keyPath: key] = $0; manager.update(n) })
    }
}

/// The app an app icon opens, and the icon size and names shared by all app icons.
struct AppIconSettings: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let instance: WidgetInstance

    var body: some View {
        let o = AppIconOptions(instance.options)
        let style = manager.appIconStyle
        Section(L("App")) {
            HStack(spacing: 10) {
                if !o.app.isEmpty {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: o.app).resolvingSymlinksInPath().path))
                        .resizable().frame(width: 26, height: 26)
                }
                Text(o.app.isEmpty ? L("No app") : LauncherApps.name(o.app))
                if !o.app.isEmpty && !LauncherApps.isApp(o.app) {
                    Text(L("Not found")).font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                Button(L("Choose App…")) { chooseApp() }
            }
        }
        Section {
            LabeledContent(L("Icon size")) {
                Slider(value: Binding(get: { style.iconSize }, set: { manager.setAppIconStyle(iconSize: $0, label: style.label) }),
                       in: AppIconOptions.iconSizeRange, step: 4)
                Text(verbatim: "\(Int(style.iconSize)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
            }
            Toggle(L("App names"), isOn: Binding(get: { style.label }, set: { manager.setAppIconStyle(iconSize: style.iconSize, label: $0) }))
        } header: {
            Text(L("All app icons"))
        } footer: {
            Text(L("Drag an app icon on the desktop to move it. Drop apps from Finder or the Dock on this window to add more."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        manager.setApp(url.path, for: instance.id)
    }
}

/// A small live preview of the widget in the settings window (on a neutral backdrop).
struct WidgetPreview: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let instance: WidgetInstance
    let module: AnyHueWidget
    @StateObject private var runtime = WidgetRuntime()
    private static let wallpaper = WidgetComposer.neutralWallpaper(size: CGSize(width: 400, height: 400), scale: 1)

    var body: some View {
        let size = instance.points
        let k = min(1, 220 / max(size.width, size.height))
        WidgetHostView(module: module, context: manager.context(for: instance), runtime: runtime)
            .environment(\.widgetBackdrop, .image(Self.wallpaper))
            .scaleEffect(k)
            .frame(width: size.width * k, height: size.height * k)
            .padding(10)
            .background(Image(decorative: Self.wallpaper, scale: 1).resizable().clipShape(RoundedRectangle(cornerRadius: 12)))
            .onAppear {
                let id = instance.id
                runtime.start(module) { [manager] in manager.context(for: manager.board.widgets.first { $0.id == id } ?? instance) }
            }
            .onDisappear { runtime.stop() }
    }
}

/// One schema field.
struct FieldEditor: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    let field: WidgetField
    let instance: WidgetInstance
    @State private var draft = ""
    @State private var secret = ""

    var current: String { instance.options[field.key] ?? field.defaultValue }

    func commit(_ v: String) {
        guard v != current else { return }
        var n = instance; n.options[field.key] = v; manager.update(n)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch field.kind {
            case .text(let placeholder):
                TextField(field.label, text: $draft, prompt: Text(placeholder))
                    .onSubmit { commit(draft) }
                    .onAppear { draft = current }
                    .onDisappear { commit(draft) }
            case .multiline(let placeholder):
                Text(field.label)
                TextEditor(text: $draft).font(.body.monospaced()).frame(minHeight: 70)
                    .overlay(alignment: .topLeading) {
                        if draft.isEmpty { Text(placeholder).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false) }
                    }
                    .onAppear { draft = current }
                    .onDisappear { commit(draft) }
                Button("Save") { commit(draft) }.controlSize(.small).disabled(draft == current)
                    .help(draft == current ? L("No changes to save yet") : L("Save your changes"))
            case .number(let lo, let hi, let step):
                Stepper(value: Binding(get: { Double(current) ?? lo }, set: { commit(String(format: "%g", $0)) }), in: lo...hi, step: step) {
                    LabeledContent(field.label, value: current)
                }
            case .toggle:
                Toggle(field.label, isOn: Binding(get: { ["1", "true", "yes", "on"].contains(current.lowercased()) },
                                                  set: { commit($0 ? "true" : "false") }))
            case .choice(let choices):
                Picker(field.label, selection: Binding(get: { current }, set: { commit($0) })) {
                    ForEach(choices, id: \.value) { Text($0.label).tag($0.value) }
                }
            case .image:
                ImageField(label: field.label, value: current.isEmpty ? nil : current) { commit($0 ?? "") }
            case .secret:
                HStack {
                    SecureField(field.label, text: $secret, prompt: Text(Keychain.get(field.key) == nil ? L("Not set") : L("Saved in Keychain")))
                    Button("Save") { Keychain.set(secret, for: field.key); secret = ""; manager.update(instance) }.disabled(secret.isEmpty)
                        .help(secret.isEmpty ? L("Type or paste a token first") : L("Save it in your Keychain"))
                    if Keychain.get(field.key) != nil {
                        Button("Forget") { Keychain.set(nil, for: field.key); manager.update(instance) }
                    }
                }
            case .commandSpec:
                Picker(field.label, selection: Binding(get: { current }, set: { commit($0) })) {
                    Text("Choose…").tag("")
                    ForEach(manager.board.commands) { spec in
                        Text(spec.isApproved ? spec.name : L("\(spec.name) (not approved)")).tag(spec.id)
                    }
                }
            }
            if let help = field.help {
                Text(help).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Pick, preview and clear an imported picture.
struct ImageField: View {
    let label: String
    let value: String?
    let set: (String?) -> Void
    @State private var error: String?

    var body: some View {
        LabeledContent(label) {
            HStack {
                if let value, let img = CustomImageStore.shared.image(named: value) {
                    Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Button(value == nil ? L("Choose…") : L("Replace…")) { choose() }
                if value != nil { Button("Remove") { set(nil) } }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in loadDroppedImage(providers) { importFile($0) } }
        if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = CustomImageStore.importTypes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url)
    }

    private func importFile(_ url: URL) {
        do { set(try CustomImageStore.shared.importImage(at: url)); error = nil } catch { self.error = error.localizedDescription }
    }
}

/// Declarative widgets: JSON + a command or HTTPS URL. Nothing runs until the user approves the exact source.
struct CommandSourcesView: View {
    @EnvironmentObject var manager: DesktopWidgetManager
    @State private var json = CommandSourcesView.template
    @State private var error: String?
    @State private var pendingApproval: CommandWidgetSpec?
    @State private var testResult: [String: String] = [:]
    @State private var testAfterApproval: String?

    static let template = CommandWidgetSpec.exampleJSON

    var body: some View {
        Form {
            Section {
                Text("A custom widget shows a number, gauge, label or bar chart from JSON. The JSON comes from a command you add here (it must print JSON) or from an https:// URL. Hue only runs sources you added and approved, runs commands without a shell (unless the command itself is /bin/sh), stops them after the time limit, and never runs a changed command until you approve it again.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Your sources") {
                if manager.board.commands.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                ForEach(manager.board.commands) { spec in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(spec.name).font(.headline)
                            Text(verbatim: spec.display.rawValue).font(.caption).padding(.horizontal, 6).background(Capsule().fill(.quaternary))
                            Spacer()
                            if spec.isApproved {
                                Label("Approved", systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.caption)
                            } else {
                                Button("Approve…") { pendingApproval = spec }
                            }
                            // Not approved yet: "Test" asks for approval first instead of being greyed out.
                            Button("Test") { if spec.isApproved { test(spec) } else { testAfterApproval = spec.id; pendingApproval = spec } }
                                .help(spec.isApproved ? L("Run it once now and show the result") : L("You'll be asked to approve it first"))
                            Button(role: .destructive) { manager.removeCommand(spec.id) } label: { Image(systemName: "trash") }
                        }
                        Text(spec.sourceDescription).font(.caption.monospaced()).textSelection(.enabled)
                            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.6)))
                        Text(L("Every \(Int(spec.effectiveInterval)) s · time limit \(String(format: "%g", spec.effectiveTimeout)) s"))
                            .font(.caption).foregroundStyle(.secondary)
                        if let r = testResult[spec.id] { Text(r).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section("Add a source (JSON)") {
                TextEditor(text: $json).font(.caption.monospaced()).frame(minHeight: 200)
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
                HStack {
                    Button("Add") { add() }.buttonStyle(.borderedProminent)
                    Button("Reset template") { json = Self.template; error = nil }
                    Spacer()
                    Link("Format reference", destination: URL(string: "https://github.com/hina-kura49/hue/blob/main/docs/widgets.md#custom-json-widgets")!)
                }
            }
        }
        .formStyle(.grouped)
        .alert("Run this command?", isPresented: Binding(get: { pendingApproval != nil }, set: { if !$0 { pendingApproval = nil } }),
               presenting: pendingApproval) { spec in
            Button("Approve") {
                manager.approveCommand(spec.id); pendingApproval = nil
                if testAfterApproval == spec.id, let approved = manager.board.commands.first(where: { $0.id == spec.id }) { test(approved) }
                testAfterApproval = nil
            }
            Button("Cancel", role: .cancel) { pendingApproval = nil; testAfterApproval = nil }
        } message: { spec in
            Text(Self.approvalMessage(spec))
        }
    }

    private static func approvalMessage(_ spec: CommandWidgetSpec) -> String {
        let interval: Int = Int(spec.effectiveInterval)
        let limit: String = String(format: "%g", spec.effectiveTimeout)
        let intro: String = L("Hue will run this every \(interval) s as you, with a time limit of \(limit) s:")
        let outro: String = L("Only approve commands you understand.")
        return [intro, spec.sourceDescription, outro].joined(separator: "\n\n")
    }

    private func add() {
        do {
            let spec = try CommandWidgetSpec.decode(Data(json.utf8))
            manager.addCommand(spec)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func test(_ spec: CommandWidgetSpec) {
        testResult[spec.id] = L("Running…")
        Task {
            do {
                let v = try await CommandRunner.fetch(spec)
                testResult[spec.id] = L("OK:") + " " + [v.number.map { String(format: "%g", $0) }, v.label,
                                                v.series.isEmpty ? nil : v.series.map { String(format: "%g", $0) }.joined(separator: ", ")]
                    .compactMap { $0 }.joined(separator: " · ")
            } catch {
                testResult[spec.id] = L("Error:") + " " + error.localizedDescription
            }
        }
    }
}
