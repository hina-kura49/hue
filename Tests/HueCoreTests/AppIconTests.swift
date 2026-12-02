import XCTest
import CoreGraphics
@testable import HueCore
@testable import HueWidgets

final class AppIconTests: XCTestCase {
    // MARK: Options

    func testOptionsDefaultsWhenMissing() {
        let o = AppIconOptions([:])
        XCTAssertEqual(o.app, "")
        XCTAssertEqual(o.iconSize, AppIconOptions.defaultIconSize)
        XCTAssertTrue(o.label)
        XCTAssertNil(o.set)
    }

    func testOptionsParseHandEditedValues() {
        let set = UUID()
        let o = AppIconOptions(["app": "/Applications/Safari.app", "iconSize": "80", "label": "off", "set": set.uuidString])
        XCTAssertEqual(o, AppIconOptions(app: "/Applications/Safari.app", iconSize: 80, label: false, set: set))
        XCTAssertFalse(AppIconOptions(["label": "0"]).label)
        XCTAssertFalse(AppIconOptions(["label": "FALSE"]).label)
        XCTAssertTrue(AppIconOptions(["label": "true"]).label)
        XCTAssertTrue(AppIconOptions(["label": "yes"]).label)
    }

    func testOptionsClampAndIgnoreBadSizes() {
        XCTAssertEqual(AppIconOptions(["iconSize": "500"]).iconSize, 128)
        XCTAssertEqual(AppIconOptions(["iconSize": "4"]).iconSize, 32)
        XCTAssertEqual(AppIconOptions(["iconSize": "big"]).iconSize, AppIconOptions.defaultIconSize)
        XCTAssertEqual(AppIconOptions(["iconSize": "nan"]).iconSize, AppIconOptions.defaultIconSize)
        XCTAssertEqual(AppIconOptions(["set": "not-a-uuid"]).set, nil)
    }

    func testOptionsRoundTripThroughTheDictionary() {
        let o = AppIconOptions(app: "/Applications/Mail.app", iconSize: 72, label: false, set: UUID())
        XCTAssertEqual(AppIconOptions(o.dictionary), o)
        XCTAssertEqual(o.dictionary["iconSize"], "72")
        XCTAssertNil(AppIconOptions(app: "/A.app").dictionary["set"])
    }

    // MARK: Geometry

    func testGeometryFitsIconAndLabel() throws {
        let g = AppIconGeometry(iconSize: 64, label: true)
        XCTAssertEqual(g.icon.size, CGSize(width: 64, height: 64))
        XCTAssertEqual(g.icon.midX, g.size.width / 2, accuracy: 0.01)
        XCTAssertGreaterThan(g.size.width, 64)
        let label = try XCTUnwrap(g.label)
        XCTAssertGreaterThanOrEqual(label.minY, g.icon.maxY)
        XCTAssertLessThanOrEqual(label.maxY, g.size.height)
        let bare = AppIconGeometry(iconSize: 64, label: false)
        XCTAssertNil(bare.label)
        XCTAssertLessThan(bare.size.height, g.size.height)
        XCTAssertGreaterThan(AppIconGeometry(iconSize: 96, label: true).size.width, g.size.width)
    }

    // MARK: Splitting a launcher

    func testSplitFollowsTheSetsColumnsAndSpacing() {
        let apps = (1...5).map { "/Applications/A\($0).app" }
        let set = LauncherSet(name: "Dev", apps: apps, columns: 2, iconSize: 56, spacing: 40)
        let ps = AppIconLayout.placements(for: set, origin: WidgetPlacement(x: 100, y: 50))
        let geo = AppIconGeometry(iconSize: 56, label: true)
        let cell = LauncherGeometry(set: set, look: .iconsOnly).cellSize
        let stepX = max(geo.size.width, cell.width), stepY = max(geo.size.height, cell.height)
        XCTAssertEqual(ps.count, 5)
        XCTAssertEqual(ps[0], WidgetPlacement(x: 100, y: 50))
        XCTAssertEqual(ps[1], WidgetPlacement(x: 100 + stepX, y: 50))
        XCTAssertEqual(ps[2], WidgetPlacement(x: 100, y: 50 + stepY))
        XCTAssertEqual(ps[4], WidgetPlacement(x: 100, y: 50 + 2 * stepY))
        // Wide spacing: the launcher's pitch is used.
        XCTAssertEqual(stepX, 56 + 40)
    }

    func testSplitNeverOverlapsWithTightSpacing() {
        let set = LauncherSet(name: "", apps: ["/A.app", "/B.app", "/C.app"], columns: 3, iconSize: 64, spacing: 4)
        let ps = AppIconLayout.placements(for: set, origin: WidgetPlacement(x: 0, y: 0))
        let size = AppIconGeometry(iconSize: 64, label: true).size
        let rects = ps.map { CGRect(x: $0.x, y: $0.y, width: size.width, height: size.height) }
        for i in rects.indices { for j in rects.indices where i < j { XCTAssertFalse(rects[i].intersects(rects[j].insetBy(dx: 0.5, dy: 0.5))) } }
    }

    func testSplitShowsEveryAppEvenWithFixedRows() {
        let set = LauncherSet(name: "", apps: (1...7).map { "/A\($0).app" }, columns: 3, rows: 1)
        XCTAssertEqual(AppIconLayout.placements(for: set, origin: WidgetPlacement(x: 0, y: 0)).count, 7)
    }

    func testSplitKeepsIconsOnTheDisplay() {
        let set = LauncherSet(name: "", apps: (1...4).map { "/A\($0).app" }, columns: 4, iconSize: 64, spacing: 22)
        let visible = CGSize(width: 400, height: 300)
        let ps = AppIconLayout.placements(for: set, origin: WidgetPlacement(x: 300, y: 250), visible: visible)
        let size = AppIconGeometry(iconSize: 64, label: true).size
        for p in ps {
            XCTAssertGreaterThanOrEqual(p.x, 0)
            XCTAssertLessThanOrEqual(p.x + size.width, visible.width + 0.01)
            XCTAssertLessThanOrEqual(p.y + size.height, visible.height + 0.01)
        }
    }

    func testSplitOptionsCopyTheSetsLookAndRememberTheSet() {
        let set = LauncherSet(name: "Media", apps: ["/A.app", "/B.app"], iconSize: 72, labels: false)
        let os = AppIconLayout.options(for: set)
        XCTAssertEqual(os.map(\.app), ["/A.app", "/B.app"])
        XCTAssertTrue(os.allSatisfy { $0.iconSize == 72 && !$0.label && $0.set == set.id })
    }

    // MARK: Widget module

    func testAppIconWidgetIsRegisteredAndInteractive() throws {
        let w = try XCTUnwrap(WidgetRegistry.builtIn.widget(AppIconWidget.kind))
        XCTAssertTrue(w.interactive)
        XCTAssertEqual(AppIconWidget.kind, "app-icon")
    }

    func testAppIconInstanceRoundTripsInWidgetsJSON() throws {
        let o = AppIconOptions(app: "/Applications/Safari.app", iconSize: 64)
        var inst = WidgetInstance(kind: AppIconWidget.kind, size: .small, options: o.dictionary,
                                  placements: ["main": WidgetPlacement(x: 40, y: 60)], display: "main")
        inst.customSize = AppIconGeometry(o).size
        var board = WidgetBoard()
        board.widgets = [inst]
        let back = try JSONDecoder().decode(WidgetBoard.self, from: JSONEncoder().encode(board))
        XCTAssertEqual(back.widgets, [inst])
        XCTAssertEqual(AppIconOptions(back.widgets[0].options), o)
    }

    // MARK: Files and folders

    /// A temporary folder with an app bundle, a file and a folder in it.
    private func makeItems() throws -> (root: URL, app: String, file: String, folder: String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HueDesktopItems-\(UUID().uuidString)")
        let app = root.appendingPathComponent("Demo.app"), folder = root.appendingPathComponent("Projects")
        let file = root.appendingPathComponent("Notes.txt")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return (root, app.path, file.path, folder.path)
    }

    func testOptionsKeepAnyPathInTheAppKey() {
        let o = AppIconOptions(["app": "/Users/me/Desktop/Notes.txt", "iconSize": "64"])
        XCTAssertEqual(o.app, "/Users/me/Desktop/Notes.txt")
        XCTAssertEqual(o.dictionary["app"], "/Users/me/Desktop/Notes.txt")
        XCTAssertEqual(AppIconOptions(AppIconOptions(app: "/Users/me/Projects").dictionary).app, "/Users/me/Projects")
    }

    func testItemKinds() throws {
        let items = try makeItems()
        XCTAssertEqual(DesktopItem.kind(of: ""), .none)
        XCTAssertEqual(DesktopItem.kind(of: items.app), .app)
        XCTAssertEqual(DesktopItem.kind(of: items.folder), .folder)
        XCTAssertEqual(DesktopItem.kind(of: items.file), .file)
        XCTAssertEqual(DesktopItem.kind(of: items.root.appendingPathComponent("Gone.pdf").path), .missing)
        XCTAssertEqual(DesktopItem.kind(of: "relative/Notes.txt"), .missing)
    }

    func testFilesAndFoldersArePlaceableButLaunchersStayAppsOnly() throws {
        let items = try makeItems()
        for path in [items.app, items.file, items.folder] { XCTAssertTrue(DesktopItem.isPlaceable(path), path) }
        XCTAssertFalse(DesktopItem.isPlaceable(""))
        XCTAssertFalse(DesktopItem.isPlaceable(items.root.appendingPathComponent("Gone").path))
        XCTAssertTrue(LauncherApps.isApp(items.app))
        XCTAssertFalse(LauncherApps.isApp(items.file))
        XCTAssertFalse(LauncherApps.isApp(items.folder))
    }

    func testPlaceableFiltersStandardizesAndDeduplicates() throws {
        let items = try makeItems()
        let gone = items.root.appendingPathComponent("Gone.txt").path
        let messy = items.root.path + "/Projects/../Notes.txt"
        XCTAssertEqual(DesktopItem.placeable([items.file, gone, messy, items.folder, items.app]),
                       [items.file, items.folder, items.app])
    }

    func testNamesOfMissingItemsComeFromThePath() throws {
        let items = try makeItems()
        XCTAssertEqual(DesktopItem.name(items.app), "Demo")
        XCTAssertEqual(DesktopItem.name(items.folder), "Projects")
        XCTAssertEqual(DesktopItem.name(items.root.appendingPathComponent("Report.pdf").path), "Report.pdf")
        XCTAssertEqual(DesktopItem.name(items.root.appendingPathComponent("Old.app").path), "Old")
    }
}
