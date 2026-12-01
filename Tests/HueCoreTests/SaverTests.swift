import XCTest
import CoreGraphics
@testable import HueCore
@testable import HueWidgets

final class LockPrivacyTests: XCTestCase {
    func testDefaultsShowOnlyNonPersonalWidgets() {
        for k in ["clock", "weather", "system", "photo"] { XCTAssertEqual(LockPrivacy.defaultVisibility(for: k), .show, k) }
        XCTAssertEqual(LockPrivacy.defaultVisibility(for: "calendar"), .redacted)
        for k in ["ccbar", "github-stars", "command", "some-community-widget"] {
            XCTAssertEqual(LockPrivacy.defaultVisibility(for: k), .hidden, k)
        }
    }

    func testExplicitSettingWins() {
        var i = WidgetInstance(kind: "ccbar", size: .small)
        XCTAssertEqual(LockPrivacy.visibility(of: i), .hidden)
        LockPrivacy.set(.show, on: &i)
        XCTAssertEqual(LockPrivacy.visibility(of: i), .show)
        i.options[LockPrivacy.optionKey] = "nonsense"
        XCTAssertEqual(LockPrivacy.visibility(of: i), .hidden)
    }

    func testBoardWithoutSaverSettingsDecodesDefaults() throws {
        let board = try JSONDecoder().decode(WidgetBoard.self, from: Data(#"{"version":1,"widgets":[]}"#.utf8))
        XCTAssertEqual(board.saver, SaverSettings())
        XCTAssertEqual(board.saver.arrangement, .centered)
    }
}

final class SaverExportTests: XCTestCase {
    override func setUp() { super.setUp(); TestLanguage.useEnglish() }

    let registry = WidgetRegistry.builtIn
    let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9))!

    func boardWithEverything() -> (WidgetBoard, [UUID: any Sendable]) {
        var board = WidgetBoard()
        var values: [UUID: any Sendable] = [:]
        for kind in ["clock", "weather", "calendar", "system", "photo", "ccbar", "github-stars", "command"] {
            var inst = registry.makeInstance(kind)!
            if kind == "photo" { inst.options["image"] = "pic.png" }
            if kind == "command" { inst.options["spec"] = "disk" }
            if kind == "github-stars" { inst.options["repos"] = "me/private-ish" }
            let ctx = WidgetContext(instance: inst, theme: .named(nil), fields: registry.widget(kind)!.fields, isSample: true)
            if let s = registry.widget(kind)!.sample(ctx) { values[inst.id] = s }
            board.widgets.append(inst)
        }
        values[board.widgets[6].id] = [GitHubStars.Repo(fullName: "me/private-ish", stars: 12, fetchedAt: now)]
        board.commands = [CommandWidgetSpec(id: "disk", name: "Disk", display: .gauge, command: ["/bin/df", "-k"], approved: "x")]
        return (board, values)
    }

    func testDefaultPrivacyFiltering() throws {
        let (board, values) = boardWithEverything()
        let layout = SaverExport.makeLayout(board: board, registry: registry, values: values, themeID: "clear", now: now)
        let kinds = layout.items.map(\.instance.kind)
        XCTAssertEqual(kinds, ["clock", "weather", "calendar", "system", "photo"])
        let json = String(decoding: try JSONEncoder().encode(layout), as: UTF8.self)
        // Nothing from hidden widgets or calendar titles is written.
        for secret in ["Design review", "Lunch with Aki", "private-ish", "/bin/df", "usedPercent"] {
            XCTAssertFalse(json.contains(secret), secret)
        }
        let cal = try XCTUnwrap(layout.items.first { $0.instance.kind == "calendar" })
        XCTAssertEqual(cal.visibility, .redacted)
        XCTAssertNil(cal.value)
        XCTAssertEqual(cal.instance.options, [LockPrivacy.optionKey: "redacted"])
        XCTAssertEqual(cal.redacted?.text, "3 events today")
        XCTAssertTrue(layout.commands.isEmpty)
        XCTAssertEqual(layout.imageNames, ["pic.png"])
    }

    func testOptedInWidgetsCarryValuesButNotCommands() throws {
        var (board, values) = boardWithEverything()
        for i in board.widgets.indices { LockPrivacy.set(.show, on: &board.widgets[i]) }
        let layout = SaverExport.makeLayout(board: board, registry: registry, values: values, themeID: "clear", now: now)
        XCTAssertEqual(layout.items.count, 8)
        let gh = try XCTUnwrap(layout.items.first { $0.instance.kind == "github-stars" })
        let decoded = registry.widget("github-stars")!.decodeValue(try XCTUnwrap(gh.value)) as? [GitHubStars.Repo]
        XCTAssertEqual(decoded?.first?.stars, 12)
        XCTAssertEqual(layout.commands.count, 1)
        XCTAssertNil(layout.commands[0].command)
        XCTAssertNil(layout.commands[0].approved)
    }

    func testRedactedNonCalendarHasNoData() {
        var (board, values) = boardWithEverything()
        for i in board.widgets.indices { LockPrivacy.set(.redacted, on: &board.widgets[i]) }
        let layout = SaverExport.makeLayout(board: board, registry: registry, values: values, themeID: "clear", now: now)
        XCTAssertTrue(layout.items.allSatisfy { $0.value == nil && $0.visibility == .redacted })
        XCTAssertEqual(layout.items.first { $0.instance.kind == "ccbar" }?.redacted?.text, "Hidden while locked")
        XCTAssertTrue(layout.imageNames.isEmpty)
    }

    func testValueRoundTripForCodableModules() throws {
        let (board, values) = boardWithEverything()
        for inst in board.widgets {
            guard let v = values[inst.id], let module = registry.widget(inst.kind) else { continue }
            let data = try XCTUnwrap(module.encodeValue(v), inst.kind)
            XCTAssertNotNil(module.decodeValue(data), inst.kind)
        }
    }

    func testPresetsAndHiddenWeather() {
        var board = WidgetBoard()
        var weather = registry.makeInstance("weather")!
        weather.options["city"] = "Oslo"
        board.widgets = [weather]
        board.saver.source = .clockWeather
        var layout = SaverExport.makeLayout(board: board, registry: registry, values: [:], themeID: "clear")
        XCTAssertEqual(layout.items.map(\.instance.kind), ["clock", "weather", "system"])
        XCTAssertEqual(layout.items[1].instance.options["city"], "Oslo")
        LockPrivacy.set(.hidden, on: &board.widgets[0])
        layout = SaverExport.makeLayout(board: board, registry: registry, values: [:], themeID: "clear")
        XCTAssertEqual(layout.items.map(\.instance.kind), ["clock", "system"])
        board.saver.source = .clock
        layout = SaverExport.makeLayout(board: board, registry: registry, values: [:], themeID: "clear")
        XCTAssertEqual(layout.items.map(\.instance.size), [.large])
    }

    func testWriteAndReadReplacesOldFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-saver-\(UUID().uuidString)")
        let images = CustomImageStore(directory: dir.appendingPathComponent("src-images"))
        var bmp = Bitmap(width: 8, height: 8)
        bmp.withContext { $0.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        let pic = try images.store(bmp.makeCGImage())
        let out = dir.appendingPathComponent("LockScreen")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try Data("stale".utf8).write(to: out.appendingPathComponent("old-calendar.json"))

        var (board, values) = boardWithEverything()
        board.widgets[4].options["image"] = pic
        let layout = SaverExport.makeLayout(board: board, registry: registry, values: values, themeID: "pastel", now: now)
        try SaverExport.write(layout, backdrop: bmp.makeCGImage(), images: images, to: out)

        XCTAssertFalse(FileManager.default.fileExists(atPath: out.appendingPathComponent("old-calendar.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("custom-images/\(pic)").path))
        let back = try XCTUnwrap(SaverExport.read(from: out))
        XCTAssertEqual(back.themeID, "pastel")
        XCTAssertEqual(back.backdrop, SaverExport.backdropFile)
        XCTAssertEqual(back.items.map(\.instance.id), layout.items.map(\.instance.id))
        XCTAssertNotNil(SaverExport.readBackdrop(back, from: out))
        try? FileManager.default.removeItem(at: dir)
    }
}

final class SaverArrangementTests: XCTestCase {
    func testCenteredRowsFitAndDontOverlap() {
        let sizes = [WidgetSize.medium, .small, .medium, .small, .large].map { $0.points() }
        let canvas = CGSize(width: 1440, height: 900)
        let pts = SaverArrangement.centered(sizes, in: canvas)
        let rects = zip(pts, sizes).map { CGRect(origin: $0, size: $1) }
        for (i, a) in rects.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: canvas).contains(a), "\(i)")
            for b in rects[(i + 1)...] { XCTAssertFalse(a.intersects(b)) }
        }
        // Roughly centered horizontally.
        let minX = rects.map(\.minX).min()!, maxX = rects.map(\.maxX).max()!
        XCTAssertEqual(minX, canvas.width - maxX, accuracy: 200)
        XCTAssertTrue(SaverArrangement.centered([], in: canvas).isEmpty)
    }

    func testDriftStaysSmall() {
        for t in stride(from: 0.0, to: 3600, by: 7) {
            let d = SaverArrangement.drift(at: t)
            XCTAssertLessThanOrEqual(abs(d.width), 28.001); XCTAssertLessThanOrEqual(abs(d.height), 28.001)
        }
    }
}
