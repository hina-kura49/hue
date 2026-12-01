import XCTest
import CoreGraphics
@testable import HueCore

final class IconComposerTests: XCTestCase {

    func testLocateHonorsOverrideAndDisable() throws {
        XCTAssertNil(IconComposer.locate(environment: ["HUE_ICTOOL": ""]))
        XCTAssertNil(IconComposer.locate(environment: ["HUE_ICTOOL": "/nonexistent/ictool"]))
        XCTAssertEqual(IconComposer.locate(environment: ["HUE_ICTOOL": "/bin/ls"]), "/bin/ls")
    }

    func testCandidatesIncludeStandaloneAppAndXcode() {
        let c = IconComposer.candidateApps()
        XCTAssertEqual(c.first, "/Applications/Icon Composer.app")
        XCTAssertTrue(c.contains("/Applications/Xcode.app/Contents/Applications/Icon Composer.app")
                      || !FileManager.default.fileExists(atPath: "/Applications/Xcode.app"))
    }

    func testDocumentJSONIsValid() throws {
        let json = IconComposer.documentJSON(fill: RGBA(0.1, 0.5, 0.9))
        let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        let fill = obj?["fill"] as? [String: String]
        XCTAssertEqual(fill?["automatic-gradient"], "srgb:0.10000,0.50000,0.90000,1.00000")
        let layers = (obj?["groups"] as? [[String: Any]])?.first?["layers"] as? [[String: Any]]
        XCTAssertEqual(layers?.first?["image-name"] as? String, "glyph.png")
    }

    /// A stand-in for an ictool Clear export: an opaque gray plate with a brighter disc.
    func flatClearLike(size: Int = 256) -> Bitmap {
        var bmp = Bitmap(width: size, height: size)
        bmp.withContext { ctx in
            ctx.addPath(IconRenderer.squirclePath(in: CGRect(x: 0, y: 0, width: size, height: size)))
            ctx.setFillColor(RGBA(0.5, 0.5, 0.5).cgColor); ctx.fillPath()
            ctx.setFillColor(RGBA(0.85, 0.85, 0.85).cgColor)
            ctx.fillEllipse(in: CGRect(x: size / 4, y: size / 4, width: size / 2, height: size / 2))
        }
        return bmp
    }

    func testSeeThroughKeysTheBakedBackdropOut() {
        let out = IconComposer.seeThrough(flatClearLike(), ink: .white, dark: false)
        let plate = out.color(x: 128, y: 30), glyph = out.color(x: 128, y: 128)
        XCTAssertLessThan(plate.a, 0.2, "the gray plate must become see-through")
        XCTAssertGreaterThan(glyph.a, 0.85)
        XCTAssertGreaterThan(glyph.r, 0.95)
        XCTAssertEqual(out.alpha(x: 0, y: 0), 0)

        let dark = IconComposer.seeThrough(flatClearLike(), ink: .white, dark: true)
        let dp = dark.color(x: 128, y: 30)
        XCTAssertGreaterThan(dp.a, 0.3); XCTAssertLessThan(dp.a, 0.6)
        XCTAssertLessThan(dp.r, 0.1)
    }

    func testPlaceOnGridUsesTheMacOSMargins() {
        var body = Bitmap(width: 824, height: 824)
        body.withContext { $0.setFillColor(RGBA.white.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 824, height: 824)) }
        let out = IconComposer.placeOnGrid(body, size: 1024)
        XCTAssertEqual(out.alpha(x: 512, y: 512), 255)
        XCTAssertLessThan(out.alpha(x: 512, y: 40), 40)
    }

    /// Runs only where Icon Composer is installed.
    func testAppleClearKeepsRealAlpha() throws {
        guard let tool = IconComposer.locate() else { throw XCTSkip("Icon Composer is not installed") }
        IconRenderer.useVision = false
        var src = Bitmap(width: 1024, height: 1024)
        src.withContext { ctx in
            let body = IconRenderer.bodyRect(size: 1024)
            ctx.addPath(IconRenderer.squirclePath(in: body)); ctx.setFillColor(RGBA(hex: "#2f6fe4").cgColor); ctx.fillPath()
            ctx.setFillColor(RGBA.white.cgColor); ctx.fillEllipse(in: body.insetBy(dx: 230, dy: 230))
        }
        let out = try XCTUnwrap(IconComposer.render(src.makeCGImage(), settings: IconSettings(style: .clear), tool: tool))
        XCTAssertEqual(out.width, 1024)
        XCTAssertLessThan(out.alpha(x: 512, y: 200), 80, "plate")
        XCTAssertGreaterThan(out.alpha(x: 512, y: 512), 200, "glyph")
        XCTAssertEqual(out.alpha(x: 3, y: 3), 0)
    }
}
