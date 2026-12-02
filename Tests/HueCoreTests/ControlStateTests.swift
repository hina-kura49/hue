import XCTest
@testable import HueCore

final class ControlStateTests: XCTestCase {
    override func setUp() { super.setUp(); TestLanguage.useEnglish() }

    private let systemBlue = RGBA(hex: "#0a64d6")

    func testContrastRatioMatchesKnownValues() {
        XCTAssertEqual(RGBA.white.contrastRatio(with: .black), 21, accuracy: 0.01)
        XCTAssertEqual(RGBA.white.contrastRatio(with: .white), 1, accuracy: 0.001)
        // #767676 is the classic lightest gray that passes 4.5:1 on white.
        XCTAssertGreaterThanOrEqual(RGBA(hex: "#767676").contrastRatio(with: .white), 4.5)
    }

    func testEveryThemeAccentGivesReadableWhiteText() {
        // The accents of Hue's themes (Clear, Clear Dark, Tinted, Dark, Mono, Pastel, Ghostty Dark, Metal).
        let accents = ["#6fd6c4", "#7ee0d2", "#ffb340", "#64d2ff", "#f2f2f2", "#8fe3cf", "#88c0d0", "#ffffff"].map { RGBA(hex: $0) }
        for a in accents {
            let fill = a.accessibleFill(fallback: systemBlue)
            XCTAssertGreaterThanOrEqual(fill.contrastRatio(with: .white), 4.5, "accent \(a.hex) -> \(fill.hex)")
        }
    }

    func testGrayAccentsUseTheFallbackHue() {
        let fill = RGBA(hex: "#f2f2f2").accessibleFill(fallback: systemBlue)
        XCTAssertGreaterThan(fill.saturation, 0.5, "a gray primary button would look disabled")
    }

    func testSaturatedDarkColorIsKept() {
        let c = RGBA(hex: "#0a64d6")
        XCTAssertEqual(c.accessibleFill(fallback: .black), c)
    }

    private func app(_ name: String, _ access: AppAccess) -> AppEntry {
        AppEntry(path: "/Applications/\(name).app", name: name, bundleID: nil, access: access, isAppStore: false)
    }

    func testApplyAvailability() {
        let a = app("A", .writable), p = app("P", .protected), l = app("L", .locked(owner: "root")), s = app("S", .system)
        let all = [a, p, l, s]
        XCTAssertEqual(ApplyAvailability.evaluate(apps: all, checked: [], appManagementAllowed: false), .nothingChecked)
        XCTAssertEqual(ApplyAvailability.evaluate(apps: all, checked: [s.path], appManagementAllowed: true), .nothingChecked)
        XCTAssertEqual(ApplyAvailability.evaluate(apps: all, checked: [p.path], appManagementAllowed: false), .needsAppManagement(count: 1))
        XCTAssertEqual(ApplyAvailability.evaluate(apps: all, checked: [p.path], appManagementAllowed: true), .ready(count: 1, needsPassword: 0))
        XCTAssertEqual(ApplyAvailability.evaluate(apps: all, checked: [a.path, p.path, l.path], appManagementAllowed: false),
                       .ready(count: 2, needsPassword: 1))
    }

    func testPrivilegedHelperRemovesThePasswordPrompt() {
        let a = app("A", .writable), l = app("L", .locked(owner: "root"))
        let ready = ApplyAvailability.evaluate(apps: [a, l], checked: [a.path, l.path], appManagementAllowed: true,
                                               helperInstalled: true)
        XCTAssertEqual(ready, .ready(count: 2, needsPassword: 0))
        XCTAssertFalse(ready.hint.contains("password"))
    }

    func testApplyTitlesAndHintsExplainTheState() {
        XCTAssertEqual(ApplyAvailability.ready(count: 1, needsPassword: 0).title, "Apply to 1 app")
        XCTAssertEqual(ApplyAvailability.ready(count: 12, needsPassword: 0).title, "Apply to 12 apps")
        XCTAssertTrue(ApplyAvailability.nothingChecked.hint.contains("theme"))
        XCTAssertTrue(ApplyAvailability.needsAppManagement(count: 3).hint.contains("System Settings"))
        XCTAssertFalse(ApplyAvailability.nothingChecked.isReady)
    }
}
