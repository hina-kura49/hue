import XCTest
@testable import HueCore

final class InstallLocationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("hue-install-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// A tiny fake app bundle with one file inside.
    private func makeApp(in folder: URL, name: String = "Hue.app", marker: String = "new") throws -> URL {
        let app = folder.appendingPathComponent(name)
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try marker.write(to: contents.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
        return app
    }

    private func marker(_ app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
    }

    /// Compares results by path (a URL may or may not end in a slash).
    private func assertResult(_ result: InstallLocation.CopyResult, _ expected: InstallLocation.CopyResult,
                              file: StaticString = #filePath, line: UInt = #line) {
        func key(_ r: InstallLocation.CopyResult) -> String {
            switch r {
            case .copied(let u): "copied " + u.standardizedFileURL.path
            case .alreadyThere(let u): "there " + u.standardizedFileURL.path
            }
        }
        XCTAssertEqual(key(result), key(expected), file: file, line: line)
    }

    func testPlace() {
        let home = URL(fileURLWithPath: "/Users/someone")
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/Applications/Hue.app"), home: home), .applications)
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/Applications/Design/Hue.app"), home: home), .applications)
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/Users/someone/Applications/Hue.app"), home: home), .applications)
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/Volumes/Hue/Hue.app"), home: home), .diskImage)
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Hue.app"), home: home), .translocated)
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/Users/someone/Downloads/Hue.app"), home: home), .elsewhere)
        // A folder whose name only starts like Applications is not Applications.
        XCTAssertEqual(InstallLocation.place(of: URL(fileURLWithPath: "/ApplicationsOld/Hue.app"), home: home), .elsewhere)
    }

    func testCopiesIntoTheFirstWritableFolderAndKeepsTheOriginal() throws {
        let downloads = root.appendingPathComponent("Downloads")
        let apps = root.appendingPathComponent("Applications")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        let source = try makeApp(in: downloads)

        let result = try InstallLocation.copy(source, to: [apps])
        let target = apps.appendingPathComponent("Hue.app")
        assertResult(result, .copied(target))
        XCTAssertEqual(try marker(target), "new")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "the copy the user opened stays where it is")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: apps.path).filter { $0.contains("partial") }
        XCTAssertEqual(leftovers, [])
    }

    func testNeverReplacesAnExistingApp() throws {
        let apps = root.appendingPathComponent("Applications")
        let existing = try makeApp(in: apps, marker: "old")
        let source = try makeApp(in: root.appendingPathComponent("Downloads"))

        let result = try InstallLocation.copy(source, to: [apps])
        assertResult(result, .alreadyThere(existing))
        XCTAssertEqual(try marker(existing), "old", "the app that was there is untouched")
    }

    func testAnExistingAppInTheSecondFolderAlsoCounts() throws {
        let system = root.appendingPathComponent("SystemApps")
        let user = root.appendingPathComponent("UserApps")
        try FileManager.default.createDirectory(at: system, withIntermediateDirectories: true)
        let existing = try makeApp(in: user, marker: "old")
        let source = try makeApp(in: root.appendingPathComponent("Downloads"))

        assertResult(try InstallLocation.copy(source, to: [system, user]), .alreadyThere(existing))
        XCTAssertFalse(FileManager.default.fileExists(atPath: system.appendingPathComponent("Hue.app").path))
    }

    func testFallsBackToTheUserFolderWhenTheFirstIsReadOnly() throws {
        let system = root.appendingPathComponent("SystemApps")
        try FileManager.default.createDirectory(at: system, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: system.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: system.path) }
        let user = root.appendingPathComponent("Home/Applications")  // missing: created on demand
        let source = try makeApp(in: root.appendingPathComponent("Downloads"))

        let result = try InstallLocation.copy(source, to: [system, user])
        assertResult(result, .copied(user.appendingPathComponent("Hue.app")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: system.appendingPathComponent("Hue.app").path))
    }

    func testThrowsWhenNothingIsWritable() throws {
        let system = root.appendingPathComponent("SystemApps")
        try FileManager.default.createDirectory(at: system, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: system.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: system.path) }
        let source = try makeApp(in: root.appendingPathComponent("Downloads"))
        XCTAssertThrowsError(try InstallLocation.copy(source, to: [system]))
    }
}
