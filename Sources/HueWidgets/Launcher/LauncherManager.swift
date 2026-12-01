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
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("Add")
        guard panel.runModal() == .OK else { return }
        insertApps(panel.urls.map(\.path), into: id, at: index)
    }

    // MARK: Internals

    internal func launchersChanged() {
        save()
        refreshWindows()
    }

    /// Launcher widgets are exactly as big as their grid.
    internal func syncLauncherSizes() {
        for i in board.widgets.indices where board.widgets[i].kind == LauncherWidget.kind {
            let set = launcherSet(for: board.widgets[i]) ?? LauncherSet(name: "")
            let look = LauncherLook(option: board.widgets[i].options[LauncherLook.optionKey])
            board.widgets[i].customSize = LauncherGeometry(set: set, look: look).size
        }
    }

    internal func launcherActions(for inst: WidgetInstance) -> LauncherActions {
        var a = LauncherActions()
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
