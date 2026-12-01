import Foundation
import AppKit
import HueCore
import HueWidgets

/// Screenshot helper (HUE_SAVER_SAMPLE=<dir>): writes a lock screen export with fictional sample data into <dir>
/// using the default privacy settings, without showing any desktop windows. Run with HUE_SUPPORT_DIR pointing at
/// a temp folder. HUE_SAVER_SAMPLE_ARRANGE=desktop|centered, HUE_SAVER_SAMPLE_PRESET=clock|clockWeather.
@MainActor
enum SaverDemo {
    static func export(to dir: String) async {
        let env = ProcessInfo.processInfo.environment
        let manager = AppDelegate.widgets
        manager.demoMode = true
        manager.setVisible(false)
        manager.removeAll()
        let u = WidgetBoard.unit
        let photo = try? CustomImageStore.shared.store(WidgetScene.landscape())
        let layout: [(String, WidgetSize, Double, Double, [String: String])] = [
            ("clock", .medium, 0, 0, ["label": "Tokyo"]),
            ("weather", .small, 4, 0, ["city": "Tokyo"]),
            ("calendar", .medium, 6, 0, [:]),
            ("system", .small, 0, 2, [:]),
            ("photo", .small, 2, 2, ["caption": "Kamakura"]),
            ("ccbar", .medium, 4, 2, [:]),
            ("github-stars", .medium, 8, 2, ["repos": "hina-kura49/ccbar\nhina-kura49/jot"]),
        ]
        for (kind, size, gx, gy, opts) in layout {
            guard var inst = await manager.add(kind) else { continue }
            inst.size = size
            for (k, v) in opts { inst.options[k] = v }
            if kind == "photo", let photo { inst.options["image"] = photo }
            inst.placements = ["demo": WidgetPlacement(x: 1440 - 40 - 12 * u + gx * u, y: 40 + gy * u)]
            inst.display = "demo"
            manager.update(inst)
        }
        var s = manager.board.saver
        s.backdrop = .gradient
        if let a = env["HUE_SAVER_SAMPLE_ARRANGE"].flatMap(SaverSettings.Arrangement.init(rawValue:)) { s.arrangement = a }
        if let p = env["HUE_SAVER_SAMPLE_PRESET"].flatMap(SaverSettings.Source.init(rawValue:)) { s.source = p }
        manager.setSaver(s)
        do {
            let l = try await manager.exportLockScreen(to: URL(fileURLWithPath: dir, isDirectory: true))
            print("exported \(l.items.count) items: " + l.items.map { "\($0.instance.kind)=\($0.visibility.rawValue)" }.joined(separator: ", "))
        } catch {
            print("export failed: \(error)")
        }
    }
}
