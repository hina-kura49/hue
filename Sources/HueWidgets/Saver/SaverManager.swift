import Foundation
import AppKit
import HueCore

/// Lock screen saver support in the widget manager: exporting the layout and cached values for the saver.
public extension DesktopWidgetManager {
    /// `~/Library/Screen Savers/Hue.saver`.
    static var installedSaverURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Screen Savers/Hue.saver", isDirectory: true)
    }
    static var isSaverInstalled: Bool { FileManager.default.fileExists(atPath: installedSaverURL.path) }

    /// The value a widget on the desktop shows right now, if it has loaded.
    func currentValue(_ id: UUID) -> (any Sendable)? { runtimes[id]?.value }

    /// Writes the saver's layout, pictures and backdrop. Values come from the widgets on the desktop; widgets
    /// that aren't running are loaded once here (by Hue, which has the permissions and network access). In demo
    /// mode sample data is used. Hidden widgets are never loaded or written.
    @discardableResult
    func exportLockScreen(to dir: URL = SaverExport.defaultDirectory) async throws -> SaverLayout {
        let draft = SaverExport.makeLayout(board: board, registry: registry, values: [:], themeID: WidgetTheme.activeID)
        var values: [UUID: any Sendable] = [:]
        let byID = Dictionary(uniqueKeysWithValues: (board.widgets).map { ($0.id, $0) })
        for item in draft.items {
            guard let module = registry.widget(item.instance.kind), !SaverLayout.liveKinds.contains(item.instance.kind) else { continue }
            let inst = byID[item.instance.id] ?? item.instance
            let ctx = context(for: inst)
            if demoMode, let s = module.sample(ctx) { values[inst.id] = s; continue }
            if let v = currentValue(inst.id) { values[inst.id] = v; continue }
            if let v = try? await module.load(ctx) { values[inst.id] = v }
        }
        let layout = SaverExport.makeLayout(board: board, registry: registry, values: values, themeID: WidgetTheme.activeID)
        let backdrop = board.saver.backdrop == .wallpaper ? SaverExport.blurredWallpaper() : nil
        try SaverExport.write(layout, backdrop: backdrop ?? WidgetComposer.neutralWallpaper(size: CGSize(width: 1600, height: 1000), scale: 1),
                              to: dir)
        return layout
    }

    /// Re-exports a moment after the board changes, when the saver is installed.
    internal func lockScreenChanged() {
        guard Self.isSaverInstalled || ProcessInfo.processInfo.environment["HUE_SAVER_AUTO_EXPORT"] != nil else { return }
        lockScreenExport?.cancel()
        lockScreenExport = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            _ = try? await self.exportLockScreen()
        }
    }

    /// Removes the exported files (used when the saver is uninstalled).
    static func removeLockScreenExport(at dir: URL = SaverExport.defaultDirectory) {
        try? FileManager.default.removeItem(at: dir)
    }
}
