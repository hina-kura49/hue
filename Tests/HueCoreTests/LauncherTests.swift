import XCTest
import CoreGraphics
@testable import HueCore
@testable import HueWidgets

final class LauncherModelTests: XCTestCase {
    func testBoardRoundTripsLaunchersHotkeyFilterAndCustomSize() throws {
        var board = WidgetBoard()
        let set = LauncherSet(name: "Dev", apps: ["/Applications/A.app", "/Applications/B.app"], columns: 3, rows: 2,
                              iconSize: 64, spacing: 20, labels: false, showTitle: false)
        board.launchers = [set]
        board.launcherHotkey = HotkeySetting(enabled: false, hotkey: Hotkey(keyCode: 4, modifiers: [.control, .option, .command]))
        board.desktopFilter = DesktopFilter(effect: .blur, strength: 0.3)
        var inst = WidgetInstance(kind: LauncherWidget.kind, size: .medium,
                                  options: [LauncherWidget.setKey: set.id.uuidString, LauncherLook.optionKey: "glass"])
        inst.customSize = CGSize(width: 250, height: 180)
        board.widgets = [inst]

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WidgetBoardStore(directory: dir)
        try store.save(board)
        let loaded = store.load()
        XCTAssertEqual(loaded, board)
        XCTAssertEqual(loaded.widgets[0].points, CGSize(width: 250, height: 180))
        // The shortcut is stored as readable text.
        let json = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(json.contains("\"control+option+command+h\""), json)
    }

    func testOldBoardsWithoutLauncherKeysStillLoad() throws {
        let old = #"{"version":1,"visible":true,"clickThrough":true,"grid":20,"widgets":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"clock","size":"small","options":{},"placements":{}}]}"#
        let board = try JSONDecoder().decode(WidgetBoard.self, from: Data(old.utf8))
        XCTAssertEqual(board.widgets.count, 1)
        XCTAssertEqual(board.launchers, [])
        XCTAssertEqual(board.launcherHotkey, HotkeySetting())
        XCTAssertFalse(board.desktopFilter.isActive)
        XCTAssertEqual(board.widgets[0].points, WidgetSize.small.points())
    }

    func testBrokenLauncherValuesAreRepairedOnLoad() throws {
        let json = #"{"name":"X","apps":["/a.app","","/a.app","/b.app"],"columns":99,"rows":-3,"iconSize":4,"spacing":500}"#
        let set = try JSONDecoder().decode(LauncherSet.self, from: Data(json.utf8))
        XCTAssertEqual(set.apps, ["/a.app", "/b.app"])
        XCTAssertEqual(set.columns, 12)
        XCTAssertEqual(set.rows, 0)
        XCTAssertEqual(set.iconSize, 32)
        XCTAssertEqual(set.spacing, 48)
        XCTAssertTrue(set.labels)
        // A bad shortcut or filter falls back to the defaults instead of dropping the whole board.
        let board = try JSONDecoder().decode(WidgetBoard.self, from: Data(#"{"launcherHotkey":{"hotkey":"hyper+banana"},"desktopFilter":{"effect":"sparkle"}}"#.utf8))
        XCTAssertEqual(board.launcherHotkey.hotkey, .defaultHome)
        XCTAssertEqual(board.desktopFilter.effect, .none)
    }

    func testInsertMovesExistingAppsInsteadOfDuplicating() {
        var s = LauncherSet(name: "", apps: ["a", "b", "c", "d"])
        XCTAssertEqual(s.insert(["x"], at: 1), ["x"])
        XCTAssertEqual(s.apps, ["a", "x", "b", "c", "d"])
        // "d" is already there: it moves to the drop point; "y" is new.
        XCTAssertEqual(s.insert(["d", "y"], at: 0), ["y"])
        XCTAssertEqual(s.apps, ["d", "y", "a", "x", "b", "c"])
        // Moving apps that sat before the drop point keeps them where the user dropped them.
        s.insert(["d"], at: 4)
        XCTAssertEqual(s.apps, ["y", "a", "x", "d", "b", "c"])
        s.insert(["z"])
        XCTAssertEqual(s.apps.last, "z")
        s.insert(["q"], at: 99)
        XCTAssertEqual(s.apps.last, "q")
    }

    func testRemoveMoveAndShift() {
        var s = LauncherSet(name: "", apps: ["a", "b", "c"])
        s.shift("a", by: -1)
        XCTAssertEqual(s.apps, ["a", "b", "c"])
        s.shift("a", by: 1)
        XCTAssertEqual(s.apps, ["b", "a", "c"])
        s.move(from: 0, to: 2)
        XCTAssertEqual(s.apps, ["a", "c", "b"])
        s.remove("c")
        XCTAssertEqual(s.apps, ["a", "b"])
        s.move(from: 5, to: 0)
        XCTAssertEqual(s.apps, ["a", "b"])
    }

    func testLookOptionDefaultsToIconsOnly() {
        XCTAssertEqual(LauncherLook(option: nil), .iconsOnly)
        XCTAssertEqual(LauncherLook(option: "nope"), .iconsOnly)
        XCTAssertEqual(LauncherLook(option: "glass"), .glass)
        XCTAssertEqual(LauncherWidget().fields.first?.defaultValue, "iconsOnly")
    }

    func testSearchRanksPrefixThenWordThenAnywhere() {
        let apps: [(path: String, name: String)] = [("/n", "Notion"), ("/f", "Firefox"), ("/o", "Obsidian"), ("/s", "System Settings"),
                                                    ("/r", "Robot"), ("/e", "Éclair"), ("/o", "Obsidian")]
        XCTAssertEqual(LauncherSearch.filter(apps, query: "ob"), ["/o", "/r"])
        XCTAssertEqual(LauncherSearch.filter(apps, query: "set"), ["/s"])
        XCTAssertEqual(LauncherSearch.filter(apps, query: "  ECL "), ["/e"])
        XCTAssertEqual(LauncherSearch.filter(apps, query: "o").first, "/o")
        XCTAssertEqual(LauncherSearch.filter(apps, query: "").count, apps.count)
        XCTAssertEqual(LauncherSearch.filter(apps, query: "zzz"), [])
    }
}

final class LauncherGeometryTests: XCTestCase {
    func testSizeFollowsColumnsRowsIconsAndSpacing() {
        let set = LauncherSet(name: "Dev", apps: (0..<7).map { "/\($0).app" }, columns: 3, iconSize: 60, spacing: 20)
        let g = LauncherGeometry(set: set, look: .iconsOnly)
        XCTAssertEqual(g.rows, 3)
        XCTAssertEqual(g.cells.count, 7)
        XCTAssertEqual(g.cellSize.width, 80)
        XCTAssertEqual(g.size.width, 2 * g.padding + 3 * 80)
        XCTAssertEqual(g.size.height, 2 * g.padding + g.titleHeight + 3 * g.cellSize.height)
        XCTAssertGreaterThan(g.titleHeight, 0)

        // The glass panel adds padding; no title, no labels make it smaller.
        let glass = LauncherGeometry(set: set, look: .glass)
        XCTAssertGreaterThan(glass.size.width, g.size.width)
        var bare = set; bare.labels = false; bare.showTitle = false
        let b = LauncherGeometry(set: bare, look: .iconsOnly)
        XCTAssertEqual(b.titleHeight, 0)
        XCTAssertLessThan(b.size.height, g.size.height)
        XCTAssertNil(b.cells[0].label)
    }

    func testCellsAreInReadingOrderInsideTheWidgetWithoutOverlaps() {
        for look in LauncherLook.allCases {
            let set = LauncherSet(name: "X", apps: (0..<10).map { "/\($0).app" }, columns: 4, iconSize: 48, spacing: 18)
            let g = LauncherGeometry(set: set, look: look)
            let bounds = CGRect(origin: .zero, size: g.size)
            for c in g.cells {
                XCTAssertTrue(bounds.contains(c.frame), "\(look) \(c.index)")
                XCTAssertTrue(c.frame.contains(c.icon))
                if let l = c.label { XCTAssertTrue(c.frame.contains(l)); XCTAssertGreaterThanOrEqual(l.minY, c.icon.maxY) }
                XCTAssertEqual(c.icon.width, 48)
            }
            for (a, b) in zip(g.cells, g.cells.dropFirst()) {
                XCTAssertFalse(a.frame.intersection(b.frame).width > 0.001 && a.frame.intersection(b.frame).height > 0.001)
            }
            XCTAssertEqual(g.cells[4].frame.minX, g.cells[0].frame.minX)
            XCTAssertGreaterThan(g.cells[4].frame.minY, g.cells[0].frame.minY)
            XCTAssertEqual(g.cell(at: CGPoint(x: g.cells[5].frame.midX, y: g.cells[5].frame.midY))?.index, 5)
        }
    }

    func testFixedRowsHideTheRestAndEmptySetsKeepOneRow() {
        let set = LauncherSet(name: "", apps: (0..<10).map { "/\($0).app" }, columns: 3, rows: 2)
        let g = LauncherGeometry(set: set, look: .glass)
        XCTAssertEqual(g.rows, 2)
        XCTAssertEqual(g.cells.count, 6)
        let empty = LauncherGeometry(set: LauncherSet(name: ""), look: .iconsOnly)
        XCTAssertEqual(empty.rows, 1)
        XCTAssertTrue(empty.cells.isEmpty)
        XCTAssertGreaterThan(empty.size.height, 0)
    }

    func testDropInsertionIndex() {
        let set = LauncherSet(name: "", apps: (0..<5).map { "/\($0).app" }, columns: 3, iconSize: 50, spacing: 20)
        let g = LauncherGeometry(set: set, look: .iconsOnly)
        let c0 = g.cells[0].frame, c1 = g.cells[1].frame, c4 = g.cells[4].frame
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: c0.minX + 5, y: c0.midY), appCount: 5), 0)
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: c0.maxX - 5, y: c0.midY), appCount: 5), 1)
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: c1.maxX - 5, y: c1.midY), appCount: 5), 2)
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: c4.minX + 2, y: c4.midY), appCount: 5), 4)
        // After the last icon, and far below or outside, it is the end.
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: c4.maxX + 30, y: c4.midY), appCount: 5), 5)
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: 9999, y: 9999), appCount: 5), 5)
        XCTAssertEqual(g.insertionIndex(at: CGPoint(x: -50, y: -50), appCount: 5), 0)
    }

    @MainActor func testManagerKeepsLauncherWidgetsAsBigAsTheirGrid() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let m = DesktopWidgetManager(store: WidgetBoardStore(directory: dir))
        m.board.visible = false  // no windows in tests
        let set = m.addLauncherSet(name: "Dev", apps: ["/a.app", "/b.app"])
        let inst = try XCTUnwrap(m.addLauncherWidget(set: set.id, look: .glass))
        XCTAssertEqual(m.board.widgets.first?.points, LauncherGeometry(set: set, look: .glass).size)
        m.insertApps(["/c.app", "/d.app", "/e.app"], into: set.id)
        let grown = try XCTUnwrap(m.launcherSet(set.id))
        XCTAssertEqual(grown.apps.count, 5)
        XCTAssertEqual(m.board.widgets.first?.points, LauncherGeometry(set: grown, look: .glass).size)
        XCTAssertEqual(m.launcherWidgets(for: set.id).map(\.id), [inst.id])
        // Saved with the other widgets.
        XCTAssertEqual(WidgetBoardStore(directory: dir).load().launchers.first?.apps.count, 5)
        m.removeLauncherSet(set.id)
        XCTAssertTrue(m.board.widgets.isEmpty)
        XCTAssertTrue(m.board.launchers.isEmpty)
        m.closeAll()
    }

    func testLaunchersStayOffTheLockScreen() {
        var board = WidgetBoard()
        board.widgets = [WidgetInstance(kind: LauncherWidget.kind, size: .medium), WidgetInstance(kind: "clock", size: .small)]
        let layout = SaverExport.makeLayout(board: board, registry: .builtIn, values: [:], themeID: "clear")
        XCTAssertEqual(layout.items.map(\.instance.kind), ["clock"])
    }
}

final class HotkeyTests: XCTestCase {
    func testParsesTheCommonSpellings() {
        let want = Hotkey(keyCode: 49, modifiers: [.control, .option])
        for s in ["control+option+space", "ctrl+opt+space", "Ctrl-Alt-Space", "⌃⌥Space", "⌃⌥ space", "option control SPACE"] {
            XCTAssertEqual(Hotkey.parse(s), want, s)
        }
        XCTAssertEqual(Hotkey.parse("cmd+shift+k"), Hotkey(keyCode: 40, modifiers: [.command, .shift]))
        XCTAssertEqual(Hotkey.parse("F19"), Hotkey(keyCode: 80, modifiers: []))
        XCTAssertEqual(Hotkey.parse("⌘-"), Hotkey(keyCode: 27, modifiers: [.command]))
        XCTAssertEqual(Hotkey.parse("cmd+-"), Hotkey(keyCode: 27, modifiers: [.command]))
        XCTAssertEqual(Hotkey.parse("ctrl+#105"), Hotkey(keyCode: 105, modifiers: [.control]))
        for bad in ["", "ctrl+", "hyper+space", "ctrl+banana", "+"] { XCTAssertNil(Hotkey.parse(bad), bad) }
    }

    func testDisplayStorageAndCodableRoundTrip() throws {
        let h = Hotkey(keyCode: 49, modifiers: [.command, .shift, .option, .control])
        XCTAssertEqual(h.display, "⌃⌥⇧⌘Space")
        XCTAssertEqual(h.storageString, "control+option+shift+command+space")
        XCTAssertEqual(Hotkey.parse(h.storageString), h)
        XCTAssertEqual(Hotkey.defaultHome.display, "⌃⌥⌘Space")
        for (code, _) in Hotkey.keys {
            let k = Hotkey(keyCode: code, modifiers: [.control])
            XCTAssertEqual(Hotkey.parse(k.storageString), k, k.storageString)
            XCTAssertEqual(Hotkey.parse(k.display), k, k.display)
        }
        let data = try JSONEncoder().encode(HotkeySetting(enabled: true, hotkey: h))
        XCTAssertEqual(try JSONDecoder().decode(HotkeySetting.self, from: data).hotkey, h)
    }

    func testModifierConversions() {
        let m: Hotkey.Modifiers = [.control, .option]
        XCTAssertEqual(m.carbon, 0x1800)
        XCTAssertEqual(Hotkey.Modifiers(carbon: 0x1800), m)
        // Carbon's fn bit (0x20000) on arrow and function keys is ignored.
        XCTAssertEqual(Hotkey.Modifiers(carbon: 0x1000 | 0x20000), [.control])
        XCTAssertEqual(Hotkey.Modifiers(cocoa: (1 << 18) | (1 << 19) | (1 << 8)), m)
        XCTAssertEqual(Hotkey.Modifiers(cocoa: (1 << 20) | (1 << 17)), [.command, .shift])
    }

    /// Entries like those of CopySymbolicHotKeys on a Mac with the default shortcuts.
    static let systemEntries: [[String: Any]] = [
        ["kHISymbolicHotKeyCode": 49, "kHISymbolicHotKeyModifiers": 0x1000, "kHISymbolicHotKeyEnabled": 1],  // ⌃Space
        ["kHISymbolicHotKeyCode": 49, "kHISymbolicHotKeyModifiers": 0x1800, "kHISymbolicHotKeyEnabled": 1],  // ⌃⌥Space
        ["kHISymbolicHotKeyCode": 49, "kHISymbolicHotKeyModifiers": 0x100, "kHISymbolicHotKeyEnabled": 1],   // ⌘Space
        ["kHISymbolicHotKeyCode": 126, "kHISymbolicHotKeyModifiers": 0x1000 | 0x20000, "kHISymbolicHotKeyEnabled": 1],
        ["kHISymbolicHotKeyCode": 4, "kHISymbolicHotKeyModifiers": 0x1800, "kHISymbolicHotKeyEnabled": 0],   // off
        ["kHISymbolicHotKeyCode": 65535, "kHISymbolicHotKeyModifiers": 0, "kHISymbolicHotKeyEnabled": 1],    // unset
        ["kHISymbolicHotKeyCode": 2, "kHISymbolicHotKeyModifiers": 0x1900, "kHISymbolicHotKeyEnabled": 1],  // unnamed
    ]

    func testSystemShortcutsFromSymbolicHotKeys() {
        let list = SystemShortcut.fromSymbolicHotKeys(Self.systemEntries)
        XCTAssertEqual(list.count, 6)
        let ctrlOptSpace = Hotkey(keyCode: 49, modifiers: [.control, .option])
        XCTAssertEqual(list[1].hotkey, ctrlOptSpace)
        XCTAssertEqual(list[1].name, SystemShortcut.knownNames[ctrlOptSpace])
        XCTAssertEqual(list[3].hotkey, Hotkey(keyCode: 126, modifiers: [.control]))
        XCTAssertFalse(list[4].enabled)
        XCTAssertEqual(list[5].name, L("a macOS keyboard shortcut"))
    }

    func testConflicts() {
        let system = SystemShortcut.fromSymbolicHotKeys(Self.systemEntries)
        // ⌃⌥Space collides with "Select the next input source" when that is on: a warning, not a block.
        let p = HotkeyCheck.problems(Hotkey(keyCode: 49, modifiers: [.control, .option]), system: system)
        XCTAssertEqual(p.count, 1)
        guard case .system = p.first else { return XCTFail("\(p)") }
        XCTAssertFalse(p[0].isBlocking)
        XCTAssertTrue(HotkeyCheck.problems(.defaultHome, system: []).isEmpty)
        XCTAssertTrue(HotkeyCheck.problems(.defaultHome, system: system).isEmpty)  // the default avoids it
        // Turned-off system shortcuts don't count.
        XCTAssertTrue(HotkeyCheck.problems(Hotkey(keyCode: 4, modifiers: [.control, .option]), system: system).isEmpty)
        XCTAssertEqual(HotkeyCheck.problems(Hotkey(keyCode: 0, modifiers: []), system: []), [.needsModifier])
        XCTAssertEqual(HotkeyCheck.problems(Hotkey(keyCode: 0, modifiers: [.shift]), system: []), [.needsModifier])
        XCTAssertTrue(HotkeyCheck.problems(Hotkey(keyCode: 80, modifiers: []), system: []).isEmpty)  // F19 alone is fine
        XCTAssertEqual(HotkeyCheck.problems(Hotkey(keyCode: 122, modifiers: []), system: []), [.needsModifier])  // F1 alone is not
        let cmdTab = HotkeyCheck.problems(Hotkey(keyCode: 48, modifiers: [.command]), system: [])
        XCTAssertTrue(cmdTab.contains { if case .reserved = $0 { true } else { false } })
        XCTAssertTrue(cmdTab.allSatisfy(\.isBlocking))
        XCTAssertTrue(HotkeyProblem.unavailable.isBlocking)
    }

    func testSuggestionSkipsConflictsAndTakenShortcuts() {
        let system = SystemShortcut.fromSymbolicHotKeys(Self.systemEntries)
        let s = HotkeyCheck.suggestion(system: system, except: .defaultHome)
        XCTAssertNotEqual(s, .defaultHome)
        XCTAssertTrue(HotkeyCheck.problems(s, system: system).isEmpty)
        XCTAssertEqual(HotkeyCheck.suggestion(system: []), .defaultHome)
        let next = HotkeyCheck.suggestion(system: system, except: .defaultHome, taken: [s])
        XCTAssertNotEqual(next, s)
    }
}

final class DesktopFilterTests: XCTestCase {
    private func wallpaper() -> CGImage {
        var bmp = Bitmap(width: 64, height: 32)
        bmp.withContext { ctx in
            ctx.setFillColor(RGBA(0.9, 0.3, 0.3).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            ctx.setFillColor(RGBA(0.2, 0.4, 0.9).cgColor); ctx.fill(CGRect(x: 32, y: 0, width: 32, height: 32))
        }
        return bmp.makeCGImage()
    }

    private func brightness(_ img: CGImage) -> Double {
        var bmp = Bitmap(width: img.width, height: img.height)
        bmp.withContext { $0.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)) }
        let px = bmp.pixels
        var sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) { sum += Double(px[i]) + Double(px[i + 1]) + Double(px[i + 2]) }
        return sum / Double(px.count / 4) / 765
    }

    func testEveryEffectFillsTheScreenSize() throws {
        for e in DesktopFilter.Effect.allCases {
            let out = try XCTUnwrap(DesktopFilterRenderer.render(wallpaper(), width: 120, height: 90, filter: DesktopFilter(effect: e), tint: .white))
            XCTAssertEqual(out.width, 120, e.rawValue)
            XCTAssertEqual(out.height, 90, e.rawValue)
        }
    }

    func testDimDarkensMoreWithStrength() throws {
        let wp = wallpaper()
        let plain = try XCTUnwrap(DesktopFilterRenderer.render(wp, width: 64, height: 32, filter: DesktopFilter(), tint: .white))
        let light = try XCTUnwrap(DesktopFilterRenderer.render(wp, width: 64, height: 32, filter: DesktopFilter(effect: .dim, strength: 0.1), tint: .white))
        let strong = try XCTUnwrap(DesktopFilterRenderer.render(wp, width: 64, height: 32, filter: DesktopFilter(effect: .dim, strength: 0.9), tint: .white))
        XCTAssertGreaterThan(brightness(plain), brightness(light))
        XCTAssertGreaterThan(brightness(light), brightness(strong))
    }

    func testStrengthIsClamped() {
        XCTAssertEqual(DesktopFilter(effect: .blur, strength: 7).strength, 1)
        XCTAssertEqual(DesktopFilter(effect: .blur, strength: -1).strength, 0)
        XCTAssertFalse(DesktopFilter().isActive)
    }
}
