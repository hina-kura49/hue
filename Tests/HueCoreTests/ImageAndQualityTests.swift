import XCTest
import AppKit
@testable import HueCore

final class CustomImageTests: XCTestCase {
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-img-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func solid(_ w: Int, _ h: Int, _ c: RGBA) -> CGImage {
        var b = Bitmap(width: w, height: h)
        b.withContext { $0.setFillColor(c.cgColor); $0.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        return b.makeCGImage()
    }

    func testAspectFitCentersAndKeepsRatio() {
        let r = CustomImageComposer.aspectFit(CGSize(width: 200, height: 100), in: CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertEqual(r, CGRect(x: 0, y: 25, width: 100, height: 50))
    }

    func testScaledToFitOnlyShrinks() {
        let big = CustomImageStore.scaledToFit(solid(3000, 1500, .white), maxPixels: 1024)
        XCTAssertEqual(big.width, 1024); XCTAssertEqual(big.height, 512)
        let small = CustomImageStore.scaledToFit(solid(64, 32, .white), maxPixels: 1024)
        XCTAssertEqual(small.width, 64)
    }

    func testImportFormatsAndDeduplicate() throws {
        let store = CustomImageStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = dir.appendingPathComponent("a.png")
        try writePNG(solid(2048, 2048, RGBA(1, 0, 0)), to: png)
        let n1 = try store.importImage(at: png), n2 = try store.importImage(at: png)
        XCTAssertEqual(n1, n2)
        XCTAssertEqual(store.image(named: n1)?.width, 1024)
        let svg = dir.appendingPathComponent("b.svg")
        try Data(##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 20"><rect width="10" height="20" fill="#0a0"/></svg>"##.utf8).write(to: svg)
        let n3 = try store.importImage(at: svg)
        let img = try XCTUnwrap(store.image(named: n3))
        XCTAssertEqual(img.height, 1024); XCTAssertEqual(img.width, 512)
        let junk = dir.appendingPathComponent("c.png"); try Data("nope".utf8).write(to: junk)
        XCTAssertThrowsError(try store.importImage(at: junk))
    }

    func testComposeFitPutsTransparentLogoOnPlateWithPadding() {
        // A transparent image with a small red square in the middle.
        var logo = Bitmap(width: 100, height: 100)
        logo.withContext { $0.setFillColor(RGBA(1, 0, 0).cgColor); $0.fill(CGRect(x: 30, y: 30, width: 40, height: 40)) }
        let img = logo.makeCGImage()
        XCTAssertTrue(CustomImageComposer.hasTransparency(img))
        let out = Bitmap(cgImage: CustomImageComposer.compose(img, custom: CustomIcon(file: "x", mode: .fit, padding: 0.2), size: 256), width: 256, height: 256)
        XCTAssertEqual(out.alpha(x: 5, y: 5), 0)                    // outside the squircle
        XCTAssertGreaterThan(out.color(x: 128, y: 60).g, 0.95)      // white plate inside the padding
        XCTAssertGreaterThan(out.color(x: 128, y: 128).r, 0.9)      // the logo in the middle
        XCTAssertLessThan(out.color(x: 128, y: 128).g, 0.1)
        // Glyph mode keeps transparency (no plate) so the style puts its own plate behind.
        let glyph = Bitmap(cgImage: CustomImageComposer.compose(img, custom: CustomIcon(file: "x", mode: .glyph, padding: 0), size: 256), width: 256, height: 256)
        XCTAssertEqual(glyph.alpha(x: 128, y: 60), 0)
    }

    func testRendererUsesImportedImageAndThemeFileCarriesIt() throws {
        let store = CustomImageStore(directory: dir)
        let name = try store.store(solid(64, 64, RGBA(0, 0, 1)))
        let custom = CustomIcon(file: name, mode: .fit, padding: 0)
        XCTAssertTrue(CustomImageComposer.hasTransparency(solid(4, 4, .white)) == false)
        let app = AppEntry(path: "/Applications/X.app", name: "X", bundleID: "x", access: .writable, isAppStore: false)
        let theme = ThemeFile.make(name: "t", apps: [app], settings: [app.path: IconSettings(style: .original, custom: custom)], images: store)
        XCTAssertNotNil(theme.apps.first?.customImage)
        var decoded = try ThemeFile.decode(theme.encoded())
        let other = CustomImageStore(directory: dir.appendingPathComponent("other"))
        decoded.importImages(into: other)
        let file = try XCTUnwrap(decoded.apps.first?.settings.custom?.file)
        XCTAssertNotNil(other.image(named: file))
        // Old settings without `custom` still decode.
        XCTAssertNil(try JSONDecoder().decode(IconSettings.self, from: Data(#"{"style":"tint","primary":{"r":1,"g":0,"b":0,"a":1},"secondary":{"r":1,"g":1,"b":1,"a":1}}"#.utf8)).custom)
    }
}

final class GlassQualityTests: XCTestCase {
    func icon(_ draw: (CGContext, CGRect) -> Void) -> CGImage {
        var b = Bitmap(width: 256, height: 256)
        b.withContext { ctx in
            let body = IconRenderer.bodyRect(size: 256)
            ctx.addPath(IconRenderer.squirclePath(in: body)); ctx.setFillColor(RGBA(hex: "#2f6fe0").cgColor); ctx.fillPath()
            draw(ctx, body)
        }
        return b.makeCGImage()
    }

    func testCleanGlyphScoresHigh() {
        let img = icon { ctx, body in ctx.setFillColor(RGBA.white.cgColor); ctx.fillEllipse(in: body.insetBy(dx: 60, dy: 60)) }
        let q = GlassQuality.assess(img, vision: false)
        XCTAssertEqual(q.method, "extracted")
        XCTAssertGreaterThan(q.score, 0.8)
        XCTAssertFalse(q.isLow)
    }

    func testNoisyIconScoresLow() {
        var rng = SystemRandomNumberGenerator()
        let img = icon { ctx, body in
            for _ in 0..<1500 {
                ctx.setFillColor(RGBA(.random(in: 0...1, using: &rng), .random(in: 0...1, using: &rng), .random(in: 0...1, using: &rng)).cgColor)
                ctx.fill(CGRect(x: body.minX + .random(in: 0...body.width, using: &rng), y: body.minY + .random(in: 0...body.height, using: &rng), width: 4, height: 4))
            }
        }
        let q = GlassQuality.assess(img, vision: false)
        XCTAssertTrue(q.isLow, "score \(q.score) \(q.reasons)")
    }

    func testHairlineGlyphIsPenalized() {
        let img = icon { ctx, body in
            ctx.setStrokeColor(RGBA.white.cgColor); ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: body.insetBy(dx: 50, dy: 50))
        }
        let q = GlassQuality.assess(img, vision: false)
        // Either the stroke is too thin to separate at all, or it is separated but flagged as hairline.
        XCTAssertTrue(q.method == "inset" || q.edgeRatio > 0.45, "\(q)")
        XCTAssertLessThan(q.score, 0.8)
    }

    func testOnlySeeThroughStylesCare() {
        XCTAssertTrue(GlassQuality.matters(for: .clear))
        XCTAssertFalse(GlassQuality.matters(for: .tint))
        XCTAssertFalse(GlassQuality.matters(for: .dark))
    }
}
