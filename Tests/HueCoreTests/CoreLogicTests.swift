import XCTest
import AppKit
@testable import HueCore
@testable import HueIconFS

final class CustomIconFSTests: XCTestCase {
    var root: String!

    override func setUpWithError() throws {
        // Resolve /var -> /private/var so paths are already normalized like real ones.
        let tmp = String(cString: realpath(NSTemporaryDirectory(), nil))
        root = (tmp.hasSuffix("/") ? String(tmp.dropLast()) : tmp) + "/hue-tests-\(UUID().uuidString)/Applications"
        try FileManager.default.createDirectory(atPath: root + "/Demo.app/Contents", withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: (root as NSString).deletingLastPathComponent)
    }

    /// Lets AppKit write a real custom icon into a scratch folder and returns that folder.
    func preparedIconFolder() throws -> String {
        let folder = (root as NSString).deletingLastPathComponent + "/prep-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let img = NSImage(size: NSSize(width: 64, height: 64))
        img.lockFocus(); NSColor.systemPink.setFill(); NSRect(x: 0, y: 0, width: 64, height: 64).fill(); img.unlockFocus()
        XCTAssertTrue(NSWorkspace.shared.setIcon(img, forFile: folder, options: []))
        return folder
    }

    func testValidateTargetAcceptsAppsInRootsOnly() throws {
        XCTAssertNoThrow(try CustomIconFS.validateTarget(root + "/Demo.app", roots: [root]))
        XCTAssertThrowsError(try CustomIconFS.validateTarget(root + "/Demo.app", roots: ["/Applications"]))
        XCTAssertThrowsError(try CustomIconFS.validateTarget(root + "/Missing.app", roots: [root]))
        XCTAssertThrowsError(try CustomIconFS.validateTarget(root + "/../Applications/Demo.app", roots: [root]))
        XCTAssertThrowsError(try CustomIconFS.validateTarget("/System/Applications/Chess.app", roots: ["/System/Applications"]))
        XCTAssertThrowsError(try CustomIconFS.validateTarget(root + "/Demo.app/Contents", roots: [root]))
    }

    func testValidateTargetRefusesSymlinks() throws {
        let link = root + "/Link.app"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: root + "/Demo.app")
        XCTAssertThrowsError(try CustomIconFS.validateTarget(link, roots: [root]))
    }

    func testAppsOneFolderDownAreAllowedButNotNestedBundles() throws {
        try FileManager.default.createDirectory(atPath: root + "/Utilities/Tool.app", withIntermediateDirectories: true)
        XCTAssertNoThrow(try CustomIconFS.validateTarget(root + "/Utilities/Tool.app", roots: [root]))
        try FileManager.default.createDirectory(atPath: root + "/Demo.app/Inner.app", withIntermediateDirectories: true)
        XCTAssertThrowsError(try CustomIconFS.validateTarget(root + "/Demo.app/Inner.app", roots: [root]))
    }

    func testInstallAndRemoveRoundTrip() throws {
        let app = root + "/Demo.app"
        let fork = try CustomIconFS.readIconFork(fromFolder: try preparedIconFolder())
        XCTAssertTrue(CustomIconFS.isIconResourceFork(fork))
        try CustomIconFS.install(fork: fork, into: app)
        XCTAssertTrue(CustomIconFS.hasCustomIcon(app))
        try CustomIconFS.remove(from: app)
        XCTAssertFalse(CustomIconFS.hasCustomIcon(app))
        XCTAssertFalse(FileManager.default.fileExists(atPath: app + "/Icon\r"))
        XCTAssertEqual(getxattr(app, "com.apple.FinderInfo", nil, 0, 0, XATTR_NOFOLLOW), -1, "all-zero FinderInfo is removed")
    }

    func testRejectsBogusForkAndSymlinkedSource() throws {
        XCTAssertFalse(CustomIconFS.isIconResourceFork([UInt8](repeating: 7, count: 400)))
        XCTAssertThrowsError(try CustomIconFS.install(fork: [1, 2, 3], into: root + "/Demo.app"))
        let folder = (root as NSString).deletingLastPathComponent + "/evil"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder + "/Icon\r", withDestinationPath: "/etc/hosts")
        XCTAssertThrowsError(try CustomIconFS.readIconFork(fromFolder: folder))
    }

    func testFinderInfoFlag() {
        let set = CustomIconFS.finderInfo(nil, customIcon: true)
        XCTAssertEqual(set.count, 32)
        XCTAssertEqual(set[8], 0x04)
        var other = [UInt8](repeating: 0, count: 32); other[8] = 0x44
        XCTAssertEqual(CustomIconFS.finderInfo(other, customIcon: false)[8], 0x40, "other flags are kept")
    }

    func testHelperCommandParsing() throws {
        let cmds: [HelperCommand] = [.setIcon(app: "/Applications/A b.app", source: "/tmp/x"),
                                     .removeIcon(app: "/Applications/C.app", modificationDate: 1700000000)]
        XCTAssertEqual(try HelperCommand.parse(cmds.flatMap(\.arguments)), cmds)
        XCTAssertThrowsError(try HelperCommand.parse([]))
        XCTAssertThrowsError(try HelperCommand.parse(["rm", "-rf", "/"]))
        XCTAssertThrowsError(try HelperCommand.parse(["set-icon", "/Applications/A.app"]))
        XCTAssertThrowsError(try HelperCommand.parse(["remove-icon", "/Applications/A.app", "-5"]))
    }

    func testHelperRunsCommandsAgainstRealFolders() throws {
        let app = root + "/Demo.app"
        XCTAssertNil(HelperCommand.run(.setIcon(app: app, source: try preparedIconFolder()), roots: [root]))
        XCTAssertTrue(CustomIconFS.hasCustomIcon(app))
        XCTAssertNil(HelperCommand.run(.removeIcon(app: app, modificationDate: 1_600_000_000), roots: [root]))
        XCTAssertFalse(CustomIconFS.hasCustomIcon(app))
        let mod = try FileManager.default.attributesOfItem(atPath: app)[.modificationDate] as? Date
        XCTAssertEqual(mod?.timeIntervalSince1970 ?? 0, 1_600_000_000, accuracy: 1)
        XCTAssertNotNil(HelperCommand.run(.removeIcon(app: app, modificationDate: 0), roots: ["/Applications"]))
    }
}

final class AdminIconWriterTests: XCTestCase {
    func testShellQuoting() {
        XCTAssertEqual(AdminIconWriter.shellQuote("/Applications/It's.app"), #"'/Applications/It'\''s.app'"#)
    }

    func testScriptEscapesForAppleScript() {
        let s = AdminIconWriter.script(helper: "/x/hue-helper", commands: [.removeIcon(app: #"/Applications/A "q" \ b.app"#, modificationDate: 0)],
                                       prompt: "Hue \"wants\"")
        XCTAssertTrue(s.hasPrefix("do shell script \""))
        XCTAssertTrue(s.contains(#"'/Applications/A \"q\" \\ b.app'"#))
        XCTAssertTrue(s.contains(#"with prompt "Hue \"wants\"""#))
        XCTAssertTrue(s.hasSuffix("with administrator privileges"))
    }

    func testParseResults() {
        let out = "ok /Applications/A.app\rerror /Applications/B: x.app: not inside an applications folder\r"
        let f = AdminIconWriter.parseResults(out, expected: ["/Applications/A.app", "/Applications/B: x.app", "/Applications/C.app"])
        XCTAssertNil(f["/Applications/A.app"])
        XCTAssertEqual(f["/Applications/B: x.app"], "not inside an applications folder")
        XCTAssertNotNil(f["/Applications/C.app"], "missing result counts as failure")
    }
}

final class ApplierTests: XCTestCase {
    func testApplyAndRestoreOnAWritableBundle() throws {
        IconRenderer.useVision = false
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("hue-apply-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let appURL = base.appendingPathComponent("Demo.app/Contents")
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        let path = base.appendingPathComponent("Demo.app").path
        let store = IconStore(directory: base.appendingPathComponent("store"))
        let app = AppEntry(path: path, name: "Demo", bundleID: "x.demo", access: .writable, isAppStore: false)
        var adminCalls = 0
        let admin: AdminPerformer = { _ in adminCalls += 1; return [:] }

        let r = IconApplier.apply([(app, IconSettings(style: .monochrome))], store: store, admin: admin)
        XCTAssertTrue(r.failures.isEmpty, "\(r.failures)")
        XCTAssertTrue(IconApplier.hasCustomIcon(path))
        XCTAssertEqual(store.records[path]?.settings.style, .monochrome)
        XCTAssertEqual(adminCalls, 0, "writable apps never use the admin prompt")
        XCTAssertTrue(IconApplier.needsReapply(store: store).isEmpty)

        XCTAssertTrue(IconApplier.restore([path], store: store, admin: admin).isEmpty)
        XCTAssertFalse(IconApplier.hasCustomIcon(path))
        XCTAssertNil(store.records[path])
    }
}

final class ReapplyPlannerTests: XCTestCase {
    let roots = ["/Applications", "/Users/me/Applications"]

    func testMapsEventPathsToBundles() {
        let events = ["/Applications/Slack.app/Contents/Info.plist", "/Applications/Slack.app",
                      "/Applications/Utilities/Tool.app/Contents/MacOS/Tool", "/Users/me/Applications/Factorio.app/",
                      "/Applications/.DS_Store", "/Library/Foo.app/Contents", "/Applications/Outer.app/Contents/Helpers/Inner.app/x"]
        XCTAssertEqual(ReapplyPlanner.bundles(forEventPaths: events, roots: roots),
                       ["/Applications/Slack.app", "/Applications/Utilities/Tool.app", "/Users/me/Applications/Factorio.app",
                        "/Applications/Outer.app"])
    }

    func testAffectedAndLost() {
        let records: Set<String> = ["/Applications/Slack.app", "/Applications/Zoom.app"]
        XCTAssertEqual(ReapplyPlanner.affected(eventPaths: ["/Applications/Slack.app/Contents"], roots: roots, records: records),
                       ["/Applications/Slack.app"])
        let lost = ReapplyPlanner.lost(records: Array(records) + ["/Applications/Gone.app"],
                                       exists: { $0 != "/Applications/Gone.app" },
                                       hasIcon: { $0 == "/Applications/Zoom.app" })
        XCTAssertEqual(lost, ["/Applications/Slack.app"])
    }

    func testLoginItemPlist() {
        let p = LoginItem.plist(executable: "/Applications/Hue.app/Contents/MacOS/Hue")
        XCTAssertEqual(p["ProgramArguments"] as? [String], ["/Applications/Hue.app/Contents/MacOS/Hue", "--background"])
        XCTAssertEqual(p["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(p["Label"] as? String, LoginItem.label)
    }
}

final class ThemeFileTests: XCTestCase {
    func app(_ name: String, _ id: String?) -> AppEntry {
        AppEntry(path: "/Applications/\(name).app", name: name, bundleID: id, access: .writable, isAppStore: false)
    }

    func testRoundTripAndMatching() throws {
        let apps = [app("Slack", "com.slack"), app("Notion", "notion.id"), app("Plain", nil)]
        let settings: [String: IconSettings] = [
            "/Applications/Slack.app": IconSettings(style: .glass),
            "/Applications/Notion.app": .original,
            "/Applications/Plain.app": IconSettings(style: .duotone, primary: RGBA(hex: "#112233"), secondary: RGBA(hex: "#ddeeff")),
        ]
        let theme = ThemeFile.make(name: "Desk", apps: apps, settings: settings)
        XCTAssertEqual(theme.apps.count, 2, "Original is skipped")
        let decoded = try ThemeFile.decode(try theme.encoded())
        XCTAssertEqual(decoded, theme)

        // On another Mac: Slack moved (match by bundle ID), Plain matched by name, a missing app reported.
        var other = decoded
        other.apps.append(.init(bundleID: "gone", name: "Gone", settings: IconSettings(style: .tint)))
        let installed = [AppEntry(path: "/Users/me/Applications/Slack.app", name: "Slack (beta)", bundleID: "com.slack", access: .writable, isAppStore: false),
                         app("plain", "different.id")]
        let (matched, missing) = other.match(installed)
        XCTAssertEqual(matched["/Users/me/Applications/Slack.app"]?.style, .glass)
        XCTAssertEqual(matched["/Applications/plain.app"]?.style, .duotone)
        XCTAssertEqual(missing.map(\.name), ["Gone"])
    }

    func testRejectsForeignJSON() {
        XCTAssertThrowsError(try ThemeFile.decode(Data(#"{"hello":"world"}"#.utf8)))
        XCTAssertThrowsError(try ThemeFile.decode(Data(#"{"format":"hue-theme","version":99,"name":"x","apps":[]}"#.utf8)))
    }
}

final class VersionTests: XCTestCase {
    func testVersionMatchesMakeAppScript() throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/make-app.sh")
        let text = try String(contentsOf: script, encoding: .utf8)
        XCTAssertTrue(text.contains("VERSION=\"\(HueInfo.version)\""))
    }
}
