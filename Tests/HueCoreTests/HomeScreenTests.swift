import XCTest
@testable import HueCore

/// The Home Screen: the clickable areas must sit exactly on the drawn icons, and the Finder / Dock changes must be
/// exactly reversible. Nothing here touches the Mac's real settings (commands go to a recorder).
final class HomeScreenTests: XCTestCase {
    private let red = RGBA(1, 0, 0)

    private func solidIcon(_ color: RGBA) -> HomeScreenRenderer.IconProvider {
        { _, px in
            var b = Bitmap(width: px, height: px)
            b.withContext { $0.setFillColor(color.cgColor); $0.fill(CGRect(x: 0, y: 0, width: px, height: px)) }
            return b.makeCGImage()
        }
    }

    private func sampleLayout() -> HomeScreenLayout {
        let apps = (1...10).map { "/Applications/App\($0).app" }
        var l = HomeScreenLayout(background: HomeBackground(kind: .color, color: .black), iconSize: 60, spacingX: 30, spacingY: 20, labels: true)
        l.groups = [HomeIconGroup(apps: Array(apps.prefix(7)) + [HomeIconGroup.spacer, apps[7]], columns: 4, anchor: .topLeft, offsetX: 50, offsetY: 120),
                    HomeIconGroup(apps: [apps[8], HomeIconGroup.spacer, apps[9]], anchor: .bottom, offsetX: 0, offsetY: 30, panel: true, dock: true)]
        l.tiles = [HomeTile(kind: .clock, anchor: .topRight, offsetX: 40, offsetY: 40, width: 300, height: 140)]
        return l
    }

    private func render(_ layout: HomeScreenLayout, _ w: Int = 2560, _ h: Int = 1600, scale: Double = 2,
                        options: HomeScreenRenderer.Options = .init(liveText: false)) -> HomeScreenRenderer.Result {
        HomeScreenRenderer.render(layout, width: w, height: h, scale: scale, icons: solidIcon(red), names: { _ in "App" }, options: options)
    }

    // MARK: Geometry ↔ picture

    func testIconsAreDrawnExactlyWhereTheHotspotsAre() {
        let r = render(sampleLayout())
        XCTAssertEqual(r.drawnIcons.count, r.geometry.icons.count)
        for (drawn, item) in zip(r.drawnIcons, r.geometry.icons) {
            XCTAssertEqual(drawn.app, item.app)
            XCTAssertEqual(drawn.rect, item.icon)
            XCTAssertTrue(item.hotspot.contains(item.icon))
            // Whole pixels, so the link layer and the picture can't disagree by a fraction.
            for v in [item.icon.minX, item.icon.minY, item.icon.width, item.icon.height] { XCTAssertEqual(v, v.rounded()) }
        }
    }

    func testRenderedPixelsMatchTheIconRectangles() {
        let r = render(sampleLayout())
        let bmp = Bitmap(cgImage: r.image, width: r.image.width, height: r.image.height)
        func isRed(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let c = bmp.color(x: Int(x), y: Int(y))
            return c.r > 0.9 && c.g < 0.1 && c.b < 0.1
        }
        for item in r.geometry.icons {
            let i = item.icon
            // Every corner pixel inside the rectangle is the icon; the pixels just outside are not.
            XCTAssertTrue(isRed(i.minX, i.minY), "\(item.app) top-left")
            XCTAssertTrue(isRed(i.maxX - 1, i.maxY - 1), "\(item.app) bottom-right")
            XCTAssertTrue(isRed(i.midX, i.midY))
            XCTAssertFalse(isRed(i.minX - 1, i.midY), "\(item.app) left edge")
            XCTAssertFalse(isRed(i.maxX, i.midY), "\(item.app) right edge")
            XCTAssertFalse(isRed(i.midX, i.minY - 1), "\(item.app) top edge")
            XCTAssertFalse(isRed(i.midX, i.maxY), "\(item.app) bottom edge")
            // A click in the middle of the drawn icon finds this app.
            XCTAssertEqual(r.geometry.icon(at: CGPoint(x: i.midX, y: i.midY))?.app, item.app)
        }
    }

    func testDebugOverlayOutlinesTheHotspots() {
        let r = render(sampleLayout(), options: .init(liveText: false, debugHotspots: true))
        let bmp = Bitmap(cgImage: r.image, width: r.image.width, height: r.image.height)
        let h = r.geometry.icons[0].hotspot
        let edge = bmp.color(x: Int(h.minX) + 1, y: Int(h.midY))
        XCTAssertGreaterThan(edge.r, 0.9); XCTAssertLessThan(edge.g, 0.2)
    }

    func testSpacersLeaveEmptyCellsWithoutHotspots() {
        let g = HomeScreenGeometry(layout: sampleLayout(), width: 2560, height: 1600, scale: 2)
        XCTAssertEqual(g.icons.count, 10)
        XCTAssertFalse(g.icons.contains { $0.app == HomeIconGroup.spacer })
        // In the grid the spacer is index 7, so App8 sits in the last column of the second row.
        let app8 = g.icons.first { $0.app == "/Applications/App8.app" }!
        let app4 = g.icons.first { $0.app == "/Applications/App4.app" }!
        XCTAssertEqual(app8.index, 8)
        XCTAssertEqual(app8.icon.minX, g.icons[0].icon.minX)  // index 8 → column 0, row 2
        XCTAssertEqual(app4.icon.minY, g.icons[0].icon.minY)
    }

    func testAnchorsKeepBlocksOnScreen() {
        let g = HomeScreenGeometry(layout: sampleLayout(), width: 2560, height: 1600, scale: 2)
        let canvas = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        for i in g.icons { XCTAssertTrue(canvas.contains(i.hotspot), "\(i.app) is off screen") }
        let dock = g.panels.first { $0.dock }!
        XCTAssertEqual(dock.rect.midX, 1280, accuracy: 1)
        XCTAssertEqual(dock.rect.maxY, 1600 - 60)  // 30 pt from the bottom at 2x
        XCTAssertEqual(g.tiles[0].rect, CGRect(x: 2560 - 80 - 600, y: 80, width: 600, height: 280))
        XCTAssertEqual(g.icons[0].icon.origin, CGPoint(x: 100, y: 240))
    }

    func testLabelsAreBelowTheIconAndInsideTheHotspot() {
        let g = HomeScreenGeometry(layout: sampleLayout(), width: 2560, height: 1600, scale: 2)
        let first = g.icons[0]
        let label = try! XCTUnwrap(first.label)
        XCTAssertGreaterThan(label.minY, first.icon.maxY)
        XCTAssertTrue(first.hotspot.contains(label))
        XCTAssertEqual(label.midX, first.icon.midX, accuracy: 1)
        // Dock rows never have labels.
        XCTAssertNil(g.icons.last!.label)
        XCTAssertEqual(g.icons.last!.hotspot, g.icons.last!.icon)
    }

    func testScreenCoordinatesRoundTrip() {
        let g = HomeScreenGeometry(layout: sampleLayout(), width: 2560, height: 1600, scale: 2)
        // A second display to the left of the main one (negative x), 1280x800 points.
        let screen = CGRect(x: -1280, y: 100, width: 1280, height: 800)
        let icon = g.icons[0].icon  // (100, 240) 120x120 pixels from the top-left
        let r = g.screenRect(icon, screenFrame: screen)
        XCTAssertEqual(r, CGRect(x: -1280 + 50, y: 100 + 800 - 120 - 60, width: 60, height: 60))
        let back = g.picturePoint(CGPoint(x: r.midX, y: r.midY), screenFrame: screen)
        XCTAssertEqual(back.x, icon.midX, accuracy: 0.001)
        XCTAssertEqual(back.y, icon.midY, accuracy: 0.001)
        XCTAssertEqual(g.icon(at: back)?.app, g.icons[0].app)
    }

    func testFillCoversTheScreenKeepingTheAspect() {
        let r = HomeScreenRenderer.fill(CGSize(width: 2560, height: 1440), into: CGRect(x: 0, y: 0, width: 2560, height: 1600))
        XCTAssertEqual(r.height, 1600, accuracy: 0.01)
        XCTAssertEqual(r.width / r.height, 2560.0 / 1440.0, accuracy: 0.0001)
        XCTAssertEqual(r.midX, 1280, accuracy: 0.01)
    }

    // MARK: Model

    func testLayoutRoundTripsAndShortFilesDecode() throws {
        let l = sampleLayout()
        XCTAssertEqual(try HomeScreenLayout.decode(l.encoded()), l)
        let short = #"{"iconSize": 80, "groups": []}"#
        let d = try HomeScreenLayout.decode(Data(short.utf8))
        XCTAssertEqual(d.iconSize, 80)
        XCTAssertEqual(d.dock.mode, .keep)
        XCTAssertTrue(d.labels)
    }

    func testPresetsPlaceEveryApp() {
        let apps = (1...12).map { "/Applications/A\($0).app" }
        for p in HomeScreenLayout.Preset.allCases {
            let l = HomeScreenLayout.preset(p, apps: apps)
            let g = HomeScreenGeometry(layout: l, width: 2880, height: 1800, scale: 2)
            XCTAssertEqual(Set(g.icons.map(\.app)).count, p == .panel ? 8 : 12, "\(p)")
            let canvas = CGRect(x: 0, y: 0, width: 2880, height: 1800)
            for i in g.icons { XCTAssertTrue(canvas.contains(i.hotspot), "\(p): \(i.app)") }
            // Blocks never overlap each other or a tile.
            let boxes = g.tiles.map(\.rect) + g.icons.map(\.hotspot)
            for (a, x) in boxes.enumerated() { for y in boxes[(a + 1)...] { XCTAssertFalse(x.intersects(y), "\(p) overlap") } }
        }
    }

    func testStoreKeepsLayoutAndState() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HomeScreenStore(directory: dir)
        XCTAssertNil(store.loadLayout())
        let layout = sampleLayout()
        try store.saveLayout(layout)
        XCTAssertEqual(store.loadLayout(), layout)
        var st = HomeScreenState()
        st.active = true
        st.originals["DISPLAY"] = WallpaperOriginal(url: "file:///System/Library/Desktop%20Pictures/x.heic", scaling: 3, allowClipping: true)
        st.desktopFiles = .unset
        try store.saveState(st)
        XCTAssertEqual(store.loadState(), st)
        let a = try store.newPictureURL(display: "DISPLAY", date: Date(timeIntervalSince1970: 1))
        let b = try store.newPictureURL(display: "DISPLAY", date: Date(timeIntervalSince1970: 2))
        XCTAssertNotEqual(a, b)  // macOS caches desktop pictures by path
    }

    // MARK: Desktop files

    func testDesktopFilesRestoreTheExactPreviousValue() throws {
        XCTAssertEqual(DesktopFiles.parse("0\n"), .bool(false))
        XCTAssertEqual(DesktopFiles.parse("1"), .bool(true))
        XCTAssertEqual(DesktopFiles.restoreCommands(.unset).map(\.description),
                       ["defaults delete com.apple.finder CreateDesktop", "killall Finder"])
        XCTAssertEqual(DesktopFiles.restoreCommands(.bool(true)).first?.description, "defaults write com.apple.finder CreateDesktop -bool true")
        XCTAssertEqual(DesktopFiles.hideCommands().map(\.description),
                       ["defaults write com.apple.finder CreateDesktop -bool false", "killall Finder"])

        let rec = RecordingCommandRunner()
        rec.responses[DesktopFiles.readCommand] = (1, Data())  // key not set
        XCTAssertEqual(try DesktopFiles.hide(runner: rec), .unset)
        rec.responses[DesktopFiles.readCommand] = (0, Data("1\n".utf8))
        XCTAssertEqual(try DesktopFiles.hide(runner: rec), .bool(true))
        XCTAssertEqual(rec.commands.filter { $0.executable.hasSuffix("killall") }.count, 2)
    }

    // MARK: Dock

    /// A trimmed export of a real com.apple.dock domain.
    static let dockFixture = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>autohide</key><false/>
        <key>orientation</key><string>bottom</string>
        <key>tilesize</key><integer>64</integer>
        <key>show-recents</key><true/>
        <key>persistent-apps</key>
        <array>
            <dict>
                <key>tile-data</key>
                <dict>
                    <key>bundle-identifier</key><string>com.apple.Safari</string>
                    <key>file-data</key>
                    <dict><key>_CFURLString</key><string>file:///Applications/Safari.app/</string><key>_CFURLStringType</key><integer>15</integer></dict>
                    <key>file-label</key><string>Safari</string>
                </dict>
                <key>tile-type</key><string>file-tile</string>
            </dict>
        </array>
        <key>persistent-others</key>
        <array><dict><key>tile-type</key><string>directory-tile</string></dict></array>
    </dict>
    </plist>
    """

    func testMinimalDockRewritesOnlyTheManagedKeys() throws {
        let current = try XCTUnwrap(DockConfigurator.dictionary(Data(Self.dockFixture.utf8)))
        let settings = DockSettings(mode: .minimal, favorites: ["/Applications/Ghostty.app", HomeIconGroup.spacer, "/Applications/Obsidian App.app"],
                                    staticOnly: true, tileSize: 300, autoHide: true)
        let out = DockConfigurator.configuredDomain(current, settings: settings,
                                                    bundleID: { $0.contains("Ghostty") ? "com.mitchellh.ghostty" : nil },
                                                    label: { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") })
        let apps = try XCTUnwrap(out["persistent-apps"] as? [[String: Any]])
        XCTAssertEqual(apps.count, 3)
        XCTAssertEqual(apps[0]["tile-type"] as? String, "file-tile")
        let data = try XCTUnwrap(apps[0]["tile-data"] as? [String: Any])
        XCTAssertEqual(data["bundle-identifier"] as? String, "com.mitchellh.ghostty")
        XCTAssertEqual(data["file-label"] as? String, "Ghostty")
        XCTAssertEqual((data["file-data"] as? [String: Any])?["_CFURLString"] as? String, "file:///Applications/Ghostty.app/")
        XCTAssertEqual(apps[1]["tile-type"] as? String, "spacer-tile")
        let third = try XCTUnwrap(apps[2]["tile-data"] as? [String: Any])
        XCTAssertEqual((third["file-data"] as? [String: Any])?["_CFURLString"] as? String, "file:///Applications/Obsidian%20App.app/")
        XCTAssertNil(third["bundle-identifier"])
        XCTAssertEqual(out["static-only"] as? Bool, true)
        XCTAssertEqual(out["tilesize"] as? Int, 128)  // clamped
        XCTAssertEqual(out["autohide"] as? Bool, true)
        XCTAssertEqual(out["show-recents"] as? Bool, false)
        // Untouched keys survive.
        XCTAssertEqual(out["orientation"] as? String, "bottom")
        XCTAssertEqual((out["persistent-others"] as? [Any])?.count, 1)
        // And it serializes as a plist the Dock can import.
        let round = try XCTUnwrap(DockConfigurator.dictionary(DockConfigurator.plistData(out)))
        XCTAssertEqual((round["persistent-apps"] as? [Any])?.count, 3)
    }

    func testAutoHideAndKeep() throws {
        let current = try XCTUnwrap(DockConfigurator.dictionary(Data(Self.dockFixture.utf8)))
        let hidden = DockConfigurator.configuredDomain(current, settings: DockSettings(mode: .autoHide))
        XCTAssertEqual(hidden["autohide"] as? Bool, true)
        XCTAssertEqual((hidden["persistent-apps"] as? [Any])?.count, 1)
        let kept = DockConfigurator.configuredDomain(current, settings: DockSettings(mode: .keep))
        XCTAssertEqual(NSDictionary(dictionary: kept), NSDictionary(dictionary: current))
    }

    func testDockDryRunCommandsAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-dock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dock = DockConfigurator(directory: dir)
        XCTAssertEqual(dock.plan(DockSettings(mode: .keep)), [])
        XCTAssertEqual(dock.plan(DockSettings(mode: .autoHide)).map(\.description), [
            "defaults export com.apple.dock \(dir.path)/dock-backup.plist",
            "defaults write com.apple.dock autohide -bool true",
            "killall Dock",
        ])
        XCTAssertEqual(dock.plan(DockSettings(mode: .minimal)).map(\.description)[1], "defaults import com.apple.dock \(dir.path)/dock-staged.plist")
        XCTAssertEqual(dock.restoreCommands.map(\.description), ["defaults import com.apple.dock \(dir.path)/dock-backup.plist", "killall Dock"])

        // Apply with a recorder: reads the current Dock, stages the new plist, backs up first, never writes for real.
        let rec = RecordingCommandRunner()
        rec.responses[DockConfigurator.readCommand] = (0, Data(Self.dockFixture.utf8))
        try dock.apply(DockSettings(mode: .minimal, favorites: ["/Applications/Safari.app"], tileSize: 40), runner: rec)
        XCTAssertEqual(rec.commands.map(\.description), [
            "defaults export com.apple.dock -",
            "defaults export com.apple.dock \(dir.path)/dock-backup.plist",
            "defaults import com.apple.dock \(dir.path)/dock-staged.plist",
            "killall Dock",
        ])
        let staged = try XCTUnwrap(DockConfigurator.dictionary(Data(contentsOf: dock.stagingURL)))
        XCTAssertEqual(staged["tilesize"] as? Int, 40)
        XCTAssertEqual(staged["orientation"] as? String, "bottom")

        // Once a backup exists, re-applying never overwrites it with the changed Dock.
        try Data(Self.dockFixture.utf8).write(to: dock.backupURL)
        XCTAssertFalse(dock.plan(DockSettings(mode: .autoHide)).contains(dock.exportCommand))
        let rec2 = RecordingCommandRunner()
        try dock.restore(runner: rec2)
        XCTAssertEqual(rec2.commands, dock.restoreCommands)
        XCTAssertFalse(dock.hasBackup)
    }

    func testCommandQuoting() {
        XCTAssertEqual(SystemCommand.defaults("write", "x", "k", "-string", "a b's").description, "defaults write x k -string 'a b'\\''s'")
    }
}
