import XCTest
import SwiftUI
@testable import HueCore
@testable import HueWidgets

final class WidgetRegistryTests: XCTestCase {
    struct Dummy: HueWidget {
        var id = "dummy"
        let name = "Dummy", summary = "Test", symbol = "star"
        var fields: [WidgetField] { [WidgetField("city", "City", .text(placeholder: ""), default: "Oslo"),
                                     WidgetField("token", "Token", .secret)] }
        func load(_ ctx: WidgetContext) async throws -> Int { 42 }
        func body(_ value: Int?, ctx: WidgetContext) -> some View { Text("\(value ?? 0)") }
    }

    func testBuiltInRegistryHasUniqueModulesWithSizes() {
        let ids = WidgetRegistry.builtIn.widgets.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ["clock", "calendar", "weather", "system", "photo", "github-stars", "ccbar", "command"] {
            XCTAssertNotNil(WidgetRegistry.builtIn.widget(id), id)
        }
        XCTAssertTrue(WidgetRegistry.builtIn.widgets.allSatisfy { !$0.sizes.isEmpty })
    }

    func testRegisterRejectsDuplicatesAndBadIDs() throws {
        var r = try WidgetRegistry([AnyHueWidget(Dummy())])
        XCTAssertThrowsError(try r.register(AnyHueWidget(Dummy()))) { XCTAssertEqual($0 as? WidgetRegistry.RegistryError, .duplicate("dummy")) }
        XCTAssertThrowsError(try r.register(AnyHueWidget(Dummy(id: "Bad ID"))))
        XCTAssertNoThrow(try r.register(AnyHueWidget(Dummy(id: "my-widget.2"))))
    }

    func testMakeInstanceUsesDefaultsButNeverSecrets() throws {
        let r = try WidgetRegistry([AnyHueWidget(Dummy())])
        let inst = try XCTUnwrap(r.makeInstance("dummy"))
        XCTAssertEqual(inst.options, ["city": "Oslo"])
        XCTAssertEqual(inst.size, .small)
        XCTAssertNil(r.makeInstance("nope"))
    }

    func testTypeErasedLoadAndContextDefaults() async throws {
        let w = AnyHueWidget(Dummy())
        let ctx = WidgetContext(instance: WidgetInstance(kind: "dummy", size: .small), theme: .named(nil), fields: w.fields)
        XCTAssertEqual(ctx.string("city"), "Oslo")
        let v = try await w.load(ctx)
        XCTAssertEqual(v as? Int, 42)
    }

    func testThemesResolveAndFallBackToClear() {
        XCTAssertEqual(WidgetTheme.named("clear-dark").id, "clear-dark")
        XCTAssertEqual(WidgetTheme.named("unknown").id, "clear")
        XCTAssertTrue(WidgetTheme.named("dark").dark)
    }
}

final class WidgetBoardTests: XCTestCase {
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-board-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testBoardRoundTripsWithPlacementsPerDisplay() throws {
        let store = WidgetBoardStore(directory: dir)
        XCTAssertEqual(store.load(), WidgetBoard())  // missing file -> defaults
        var board = WidgetBoard()
        board.clickThrough = false
        board.widgets = [WidgetInstance(kind: "clock", size: .medium, options: ["24h": "true"], themeOverride: "tinted",
                                        placements: ["DISPLAY-A": .init(x: 40, y: 60), "DISPLAY-B": .init(x: 0, y: 0)], display: "DISPLAY-A")]
        board.commands = [CommandWidgetSpec(id: "c", name: "C", display: .number, command: ["/bin/echo", "1"])]
        try store.save(board)
        XCTAssertEqual(store.load(), board)
    }

    func testOldOrPartialFilesDecode() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"widgets":[]}"#.utf8).write(to: dir.appendingPathComponent("widgets.json"))
        let b = WidgetBoardStore(directory: dir).load()
        XCTAssertTrue(b.visible); XCTAssertTrue(b.clickThrough); XCTAssertEqual(b.grid, 20)
    }

    func testSnapRoundsToGridAndClampsOnScreen() {
        let size = CGSize(width: 144, height: 144), screen = CGSize(width: 1000, height: 700)
        XCTAssertEqual(WidgetLayout.snap(.init(x: 47, y: 52), size: size, grid: 20, in: screen), .init(x: 40, y: 60))
        XCTAssertEqual(WidgetLayout.snap(.init(x: -30, y: 900), size: size, grid: 20, in: screen), .init(x: 0, y: 556))
    }

    func testFirstFreeAvoidsTakenSlots() {
        let size = WidgetSize.small.points(), screen = CGSize(width: 1000, height: 700)
        let a = WidgetLayout.firstFree(size: size, taken: [], in: screen)
        let rectA = CGRect(x: a.x, y: a.y, width: size.width, height: size.height)
        let b = WidgetLayout.firstFree(size: size, taken: [rectA], in: screen)
        XCTAssertFalse(CGRect(x: b.x, y: b.y, width: size.width, height: size.height).intersects(rectA))
        XCTAssertGreaterThan(a.x, 500)  // starts at the top right
    }
}

final class CommandWidgetTests: XCTestCase {
    func testParsesNumberLabelSeriesByPath() throws {
        let json = Data(#"{"data":{"items":[{"count":"42%"}],"name":"disk","hist":[1,2,3]}}"#.utf8)
        var spec = CommandWidgetSpec(id: "x", name: "X", display: .gauge, command: ["/bin/echo"], value: "data.items.0.count", label: "data.name")
        var v = try CommandWidgetOutput.parse(json, spec: spec)
        XCTAssertEqual(v.number, 42); XCTAssertEqual(v.label, "disk")
        spec.display = .series; spec.series = "data.hist"
        v = try CommandWidgetOutput.parse(json, spec: spec)
        XCTAssertEqual(v.series, [1, 2, 3])
        spec.display = .label; spec.label = "data.name"
        XCTAssertEqual(try CommandWidgetOutput.parse(json, spec: spec).label, "disk")
        // A bare number as the whole output.
        XCTAssertEqual(try CommandWidgetOutput.parse(Data("7.5".utf8), spec: CommandWidgetSpec(id: "n", name: "N", display: .number)).number, 7.5)
    }

    func testParseErrors() {
        let spec = CommandWidgetSpec(id: "x", name: "X", display: .number, value: "a.b")
        XCTAssertThrowsError(try CommandWidgetOutput.parse(Data("not json".utf8), spec: spec)) { XCTAssertEqual($0 as? CommandWidgetOutput.ParseError, .notJSON) }
        XCTAssertThrowsError(try CommandWidgetOutput.parse(Data(#"{"a":{}}"#.utf8), spec: spec)) { XCTAssertEqual($0 as? CommandWidgetOutput.ParseError, .missing("a.b")) }
        XCTAssertThrowsError(try CommandWidgetOutput.parse(Data(#"{"a":{"b":"x"}}"#.utf8), spec: spec)) { XCTAssertEqual($0 as? CommandWidgetOutput.ParseError, .notANumber("a.b")) }
    }

    func testSpecDecodeValidatesAndNeverTrustsApproval() throws {
        let spec = try CommandWidgetSpec.decode(Data(CommandWidgetSpec.exampleJSON.utf8))
        XCTAssertEqual(spec.id, "disk"); XCTAssertEqual(spec.display, .gauge); XCTAssertEqual(spec.command?.first, "/bin/sh")
        let sneaky = #"{"id":"a","name":"A","display":"number","command":["/bin/echo","1"],"approved":"anything"}"#
        XCTAssertNil(try CommandWidgetSpec.decode(Data(sneaky.utf8)).approved)
        XCTAssertThrowsError(try CommandWidgetSpec.decode(Data(#"{"id":"a","name":"A","display":"number","command":["echo"]}"#.utf8)))
        XCTAssertThrowsError(try CommandWidgetSpec.decode(Data(#"{"id":"a","name":"A","display":"number","url":"http://x"}"#.utf8)))
        XCTAssertThrowsError(try CommandWidgetSpec.decode(Data(#"{"id":"a","name":"A","display":"number"}"#.utf8)))
    }

    func testApprovalIsTiedToTheExactCommand() {
        var spec = CommandWidgetSpec(id: "a", name: "A", display: .number, command: ["/bin/echo", "1"])
        XCTAssertFalse(spec.isApproved)
        spec.approved = spec.fingerprint
        XCTAssertTrue(spec.isApproved)
        spec.command = ["/bin/echo", "2"]
        XCTAssertFalse(spec.isApproved)
        XCTAssertEqual(CommandWidgetSpec(id: "b", name: "B", display: .number, command: ["/bin/echo", "a b"]).sourceDescription, "/bin/echo 'a b'")
    }

    func testRunnerReturnsOutputAndEnforcesTimeout() throws {
        XCTAssertEqual(String(decoding: try CommandRunner.run(["/bin/echo", #"{"v":1}"#], timeout: 5), as: UTF8.self), "{\"v\":1}\n")
        let start = Date()
        XCTAssertThrowsError(try CommandRunner.run(["/bin/sleep", "5"], timeout: 0.5)) { XCTAssertEqual($0 as? CommandRunner.RunError, .timedOut(0.5)) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertThrowsError(try CommandRunner.run(["/bin/sh", "-c", "echo oops >&2; exit 3"], timeout: 5)) {
            XCTAssertEqual($0 as? CommandRunner.RunError, .failed(3, "oops"))
        }
    }

    func testFetchRefusesUnapprovedSpecs() async {
        let spec = CommandWidgetSpec(id: "a", name: "A", display: .number, command: ["/bin/echo", "1"])
        do { _ = try await CommandRunner.fetch(spec); XCTFail("should not run") }
        catch { XCTAssertEqual(error as? CommandRunner.RunError, .notApproved) }
        var ok = spec; ok.approved = ok.fingerprint
        let v = try? await CommandRunner.fetch(ok)
        XCTAssertEqual(v?.number, 1)
    }
}

final class DataSourceTests: XCTestCase {
    override func setUp() { super.setUp(); TestLanguage.useEnglish() }

    func testOpenMeteoParsing() throws {
        let place = try XCTUnwrap(OpenMeteo.parsePlace(Data(#"{"results":[{"name":"Tokyo","country":"Japan","latitude":35.69,"longitude":139.69}]}"#.utf8)))
        XCTAssertEqual(place.name, "Tokyo")
        XCTAssertNil(OpenMeteo.parsePlace(Data(#"{}"#.utf8)))
        let f = try XCTUnwrap(OpenMeteo.parseForecast(Data("""
        {"utc_offset_seconds":0,"current":{"temperature_2m":12.3,"weather_code":3,"is_day":1},
         "hourly":{"time":["2026-12-01T00:00","2026-12-01T01:00","2026-12-01T02:00"],"temperature_2m":[1,2,3]},
         "daily":{"time":["2026-12-01"],"temperature_2m_max":[14],"temperature_2m_min":[6],"weather_code":[3]}}
        """.utf8), now: ISO8601DateFormatter().date(from: "2026-12-01T01:10:00Z")!))
        XCTAssertEqual(f.temperature, 12.3); XCTAssertEqual(f.hourly, [2, 3]); XCTAssertEqual(f.high, 14)
        XCTAssertEqual(OpenMeteo.describe(61).text, "Rain")
        XCTAssertTrue(OpenMeteo.forecastURL(place)!.absoluteString.contains("latitude=35.6900"))
    }

    func testGitHubRepoNormalizationAndCache() throws {
        XCTAssertEqual(GitHubStars.normalize("https://github.com/apple/swift.git"), "apple/swift")
        XCTAssertEqual(GitHubStars.normalize(" a-b/c.d "), "a-b/c.d")
        XCTAssertNil(GitHubStars.normalize("justone"))
        XCTAssertNil(GitHubStars.normalize("a/b;rm"))
        XCTAssertEqual(GitHubStars.repos(from: "a/b, A/B\nc/d"), ["a/b", "c/d"])
        XCTAssertEqual(GitHubStars.parse(Data(#"{"full_name":"a/b","stargazers_count":7}"#.utf8))?.stars, 7)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hue-stars-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = GitHubStars.Cache(url: url)
        cache.store(.init(fullName: "a/b", stars: 3, fetchedAt: Date(timeIntervalSinceNow: -100)))
        XCTAssertEqual(cache.fresh("A/B", maxAge: 600)?.stars, 3)
        XCTAssertNil(cache.fresh("a/b", maxAge: 10))
    }

    func testCCBarStateParsing() {
        let s = CCBarUsage.parse(Data(#"{"seven_day":{"used_percentage":22.0,"resets_at":1796522400},"updated_at":1796090367}"#.utf8))
        XCTAssertEqual(s?.usedPercent, 22)
        XCTAssertEqual(s?.resetsAt, Date(timeIntervalSince1970: 1796522400))
        XCTAssertNil(CCBarUsage.parse(Data(#"{"updated_at":1}"#.utf8)))
    }

    func testSystemStatsAreInRange() {
        let s = SystemStats().sample()
        XCTAssertTrue((0...1).contains(s.cpu)); XCTAssertTrue((0...1).contains(s.memory)); XCTAssertGreaterThan(s.memoryTotalGB, 0)
    }
}

final class WidgetDragTests: XCTestCase {
    // Main display 1440x900 (menu bar 25 pt), a second display to its right, 1920x1080, top-aligned.
    let main = WidgetDrag.Display(key: "main", frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                  visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
    let side = WidgetDrag.Display(key: "side", frame: CGRect(x: 1440, y: -180, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: 1440, y: -180, width: 1920, height: 1055))

    func testSmallMovesStayClicks() {
        let start = CGPoint(x: 100, y: 100)
        XCTAssertFalse(WidgetDrag.hasStarted(from: start, to: start))
        XCTAssertFalse(WidgetDrag.hasStarted(from: start, to: CGPoint(x: 102, y: 102)))  // ~2.8 pt
        XCTAssertTrue(WidgetDrag.hasStarted(from: start, to: CGPoint(x: 104, y: 100)))
        XCTAssertTrue(WidgetDrag.hasStarted(from: start, to: CGPoint(x: 97, y: 97)))     // ~4.2 pt
    }

    func testDropIsFreeAndMeasuredFromTheTopLeft() throws {
        let frame = CGRect(x: 123, y: 875 - 37 - 200, width: 300, height: 200)
        let drop = try XCTUnwrap(WidgetDrag.drop(frame: frame, on: [main, side]))
        XCTAssertEqual(drop.key, "main")
        XCTAssertEqual(drop.placement, WidgetPlacement(x: 123, y: 37))
        XCTAssertEqual(WidgetDrag.windowFrame(drop.placement, size: frame.size, in: main.visibleFrame), frame)
    }

    func testGridSnapsOnlyWhenAsked() throws {
        let frame = CGRect(x: 123, y: 875 - 37 - 200, width: 300, height: 200)
        let drop = try XCTUnwrap(WidgetDrag.drop(frame: frame, on: [main], grid: 20))
        XCTAssertEqual(drop.placement, WidgetPlacement(x: 120, y: 40))
    }

    func testDropIsClampedOntoTheVisibleFrame() throws {
        // Hanging off the top-left corner (under the menu bar) of the main display.
        let frame = CGRect(x: -50, y: 800, width: 300, height: 200)
        let drop = try XCTUnwrap(WidgetDrag.drop(frame: frame, on: [main]))
        XCTAssertEqual(drop.placement, WidgetPlacement(x: 0, y: 0))
        // Off the bottom-right corner.
        let low = try XCTUnwrap(WidgetDrag.drop(frame: CGRect(x: 1300, y: -100, width: 300, height: 200), on: [main]))
        XCTAssertEqual(low.placement, WidgetPlacement(x: 1140, y: 675))
    }

    func testDropMovesTheWidgetToTheDisplayUnderItsCenter() throws {
        let frame = CGRect(x: 1600, y: 500, width: 300, height: 200)
        let drop = try XCTUnwrap(WidgetDrag.drop(frame: frame, on: [main, side]))
        XCTAssertEqual(drop.key, "side")
        XCTAssertEqual(drop.placement, WidgetPlacement(x: 160, y: 1055 - 180 - 700))
    }

    func testCenterOutsideEveryDisplayPicksTheBestOverlapThenTheNearest() {
        // Center in the empty area above the main display, still overlapping the side display.
        let overlapping = CGRect(x: 1300, y: 860, width: 300, height: 200)
        XCTAssertEqual(WidgetDrag.display(for: overlapping, among: [main, side])?.key, "side")
        // Completely below both displays, nearer the main one.
        let lost = CGRect(x: 200, y: -800, width: 100, height: 100)
        XCTAssertEqual(WidgetDrag.display(for: lost, among: [main, side])?.key, "main")
        XCTAssertNil(WidgetDrag.display(for: lost, among: []))
    }
}
