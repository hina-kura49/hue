import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HueCore

/// Launcher sets, launcher widgets, the Home overlay shortcut and the desktop filter, saved in widgets.json.
public extension DesktopWidgetManager {
    func launcherSet(_ id: UUID) -> LauncherSet? { board.launchers.first { $0.id == id } }

    func launcherSet(for inst: WidgetInstance) -> LauncherSet? {
        inst.options[LauncherWidget.setKey].flatMap(UUID.init(uuidString:)).flatMap(launcherSet)
    }

    /// Launcher widgets on the desktop that show a set.
    func launcherWidgets(for setID: UUID) -> [WidgetInstance] {
        board.widgets.filter { $0.kind == LauncherWidget.kind && $0.options[LauncherWidget.setKey] == setID.uuidString }
    }

    @discardableResult
    func addLauncherSet(name: String, apps: [String] = []) -> LauncherSet {
        let set = LauncherSet(name: name, apps: apps)
        board.launchers.append(set)
        launchersChanged()
        return set
    }

    func updateLauncherSet(_ set: LauncherSet) {
        guard let i = board.launchers.firstIndex(where: { $0.id == set.id }) else { return }
        var s = set
        s.clamp()
        board.launchers[i] = s
        launchersChanged()
    }

    /// Deletes a set and the launcher widgets that show it.
    func removeLauncherSet(_ id: UUID) {
        board.launchers.removeAll { $0.id == id }
        board.widgets.removeAll { $0.kind == LauncherWidget.kind && $0.options[LauncherWidget.setKey] == id.uuidString }
        launchersChanged()
    }

    func moveLauncherSets(from: IndexSet, to: Int) {
        board.launchers.move(fromOffsets: from, toOffset: to)
        launchersChanged()
    }

    func insertApps(_ paths: [String], into id: UUID, at index: Int? = nil) {
        guard let i = board.launchers.firstIndex(where: { $0.id == id }) else { return }
        board.launchers[i].insert(paths, at: index)
        launchersChanged()
    }

    func removeApp(_ path: String, from id: UUID) {
        guard let i = board.launchers.firstIndex(where: { $0.id == id }) else { return }
        board.launchers[i].remove(path)
        launchersChanged()
    }

    func shiftApp(_ path: String, in id: UUID, by delta: Int) {
        guard let i = board.launchers.firstIndex(where: { $0.id == id }) else { return }
        board.launchers[i].shift(path, by: delta)
        launchersChanged()
    }

    /// Puts a launcher widget for `setID` on the desktop (a new set with a few apps when nil).
    @discardableResult
    func addLauncherWidget(set setID: UUID? = nil, look: LauncherLook = .default) -> WidgetInstance? {
        let set = setID.flatMap(launcherSet) ?? board.launchers.first ?? addLauncherSet(name: L("Favorites"), apps: LauncherApps.starterApps)
        var inst = WidgetInstance(kind: LauncherWidget.kind, size: .medium,
                                  options: [LauncherWidget.setKey: set.id.uuidString, LauncherLook.optionKey: look.rawValue])
        inst.customSize = LauncherGeometry(set: set, look: look).size
        return place(inst)
    }

    // MARK: Single app icons

    /// App icon widgets that were split from a set.
    func appIconWidgets(from setID: UUID) -> [WidgetInstance] {
        board.widgets.filter { $0.kind == AppIconWidget.kind && AppIconOptions($0.options).set == setID }
    }

    /// The icon size and names every app icon uses (those of the first one, else the defaults).
    var appIconStyle: (iconSize: Double, label: Bool) {
        let o = board.widgets.first { $0.kind == AppIconWidget.kind }.map { AppIconOptions($0.options) } ?? AppIconOptions(app: "")
        return (o.iconSize, o.label)
    }

    /// Puts one icon per app, file or folder on the desktop, in free spots, in the same style as the other icons.
    @discardableResult
    func addAppIcons(_ paths: [String]) -> [WidgetInstance] {
        let style = appIconStyle
        return paths.filter { !$0.isEmpty }.map { path in
            let o = AppIconOptions(app: path, iconSize: style.iconSize, label: style.label)
            var inst = WidgetInstance(kind: AppIconWidget.kind, size: .small, options: o.dictionary)
            inst.customSize = AppIconGeometry(o).size
            return place(inst)
        }
    }

    /// Asks for apps, files or folders with an open panel and puts each on the desktop as its own icon.
    @discardableResult
    func chooseAppIcons() -> [WidgetInstance] {
        guard let urls = chooseItemURLs() else { return [] }
        return addAppIcons(DesktopItem.placeable(urls.map(\.path)))
    }

    /// Changes the icon size and names of every app icon, so they stay alike.
    func setAppIconStyle(iconSize: Double, label: Bool) {
        for i in board.widgets.indices where board.widgets[i].kind == AppIconWidget.kind {
            var o = AppIconOptions(board.widgets[i].options)
            o = AppIconOptions(app: o.app, iconSize: iconSize, label: label, set: o.set)
            board.widgets[i].options.merge(o.dictionary) { _, new in new }
        }
        launchersChanged()
    }

    /// Changes which app an app icon opens.
    func setApp(_ path: String, for widget: UUID) {
        guard let i = board.widgets.firstIndex(where: { $0.id == widget }) else { return }
        board.widgets[i].options[AppIconOptions.appKey] = path
        launchersChanged()
    }

    /// "Place Apps Separately": the set's launcher widgets leave the desktop and each app becomes its own icon,
    /// laid out like the launcher's grid from where the (first) launcher widget was. The set itself stays, so
    /// the Home overlay still shows its apps and the icons can be grouped again.
    @discardableResult
    func placeAppsSeparately(_ setID: UUID) -> [WidgetInstance] {
        guard let set = launcherSet(setID) else { return [] }
        let launcher = launcherWidgets(for: setID).first
        let key = launcher?.display ?? NSScreen.main?.displayKey ?? "main"
        let screen = NSScreen.screens.first { $0.displayKey == key } ?? NSScreen.main
        let origin = launcher?.placements[key] ?? WidgetPlacement(x: 24, y: 24)
        let placements = AppIconLayout.placements(for: set, origin: origin, visible: screen?.visibleFrame.size)
        board.widgets.removeAll { $0.kind == LauncherWidget.kind && $0.options[LauncherWidget.setKey] == setID.uuidString }
        board.widgets.removeAll { $0.kind == AppIconWidget.kind && AppIconOptions($0.options).set == setID }
        let added = zip(AppIconLayout.options(for: set), placements).map { o, p in
            var inst = WidgetInstance(kind: AppIconWidget.kind, size: .small, options: o.dictionary, placements: [key: p], display: key)
            inst.customSize = AppIconGeometry(o).size
            return inst
        }
        board.widgets.append(contentsOf: added)
        launchersChanged()
        return added
    }

    /// "Group into a Launcher": the icons split from the set leave the desktop and one launcher widget takes
    /// their place (at the first icon's position).
    @discardableResult
    func groupIntoLauncher(_ setID: UUID, look: LauncherLook = .default) -> WidgetInstance? {
        guard let set = launcherSet(setID) else { return nil }
        let icons = appIconWidgets(from: setID)
        board.widgets.removeAll { icons.map(\.id).contains($0.id) }
        var inst = WidgetInstance(kind: LauncherWidget.kind, size: .medium,
                                  options: [LauncherWidget.setKey: set.id.uuidString, LauncherLook.optionKey: look.rawValue])
        inst.customSize = LauncherGeometry(set: set, look: look).size
        if let first = icons.first, let key = first.display, let p = first.placements[key] {
            inst.display = key
            inst.placements[key] = p
            board.widgets.append(inst)
            launchersChanged()
            return inst
        }
        return place(inst)
    }

    func setLauncherHotkey(_ setting: HotkeySetting) {
        board.launcherHotkey = setting
        save()
        NotificationCenter.default.post(name: .hueLauncherHotkeyChanged, object: nil)
    }

    func setDesktopFilter(_ filter: DesktopFilter) {
        board.desktopFilter = filter
        save()
        filterLayer.refresh()
    }

    /// Asks for apps with an open panel (from a widget's menu).
    func chooseApps(for id: UUID, at index: Int? = nil) {
        guard let urls = chooseAppURLs() else { return }
        insertApps(urls.map(\.path), into: id, at: index)
    }

    /// An open panel for any app, file or folder (app icon widgets). App bundles are picked as items, not opened.
    func chooseItemURLs(multiple: Bool = true) -> [URL]? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = multiple
        panel.prompt = multiple ? L("Add") : L("Choose")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return nil }
        return panel.urls
    }

    private func chooseAppURLs() -> [URL]? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("Add")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return nil }
        return panel.urls
    }

    // MARK: Internals

    internal func launchersChanged() {
        save()
        refreshWindows()
    }

    /// Launcher widgets are exactly as big as their grid, app icons as their icon and name.
    internal func syncLauncherSizes() {
        for i in board.widgets.indices where board.widgets[i].kind == LauncherWidget.kind {
            let set = launcherSet(for: board.widgets[i]) ?? LauncherSet(name: "")
            let look = LauncherLook(option: board.widgets[i].options[LauncherLook.optionKey])
            board.widgets[i].customSize = LauncherGeometry(set: set, look: look).size
        }
        for i in board.widgets.indices where board.widgets[i].kind == AppIconWidget.kind {
            board.widgets[i].customSize = AppIconGeometry(AppIconOptions(board.widgets[i].options)).size
        }
    }

    internal func launcherActions(for inst: WidgetInstance) -> LauncherActions {
        var a = LauncherActions()
        if inst.kind == AppIconWidget.kind {
            let widget = inst.id
            a.removeWidget = { [weak self] in self?.remove(widget) }
            return a
        }
        guard inst.kind == LauncherWidget.kind, let set = launcherSet(for: inst) else { return a }
        let id = set.id, widget = inst.id
        a.insert = { [weak self] paths, index in self?.insertApps(paths, into: id, at: index) }
        a.remove = { [weak self] path in self?.removeApp(path, from: id) }
        a.shift = { [weak self] path, d in self?.shiftApp(path, in: id, by: d) }
        a.addApps = { [weak self] in self?.chooseApps(for: id) }
        a.edit = { [weak self] in self?.onEditLauncher?(id) }
        a.removeWidget = { [weak self] in self?.remove(widget) }
        return a
    }
}

public extension Notification.Name {
    /// The Home overlay shortcut changed in widgets.json; the overlay registers it again.
    static let hueLauncherHotkeyChanged = Notification.Name("HueLauncherHotkeyChanged")
}
