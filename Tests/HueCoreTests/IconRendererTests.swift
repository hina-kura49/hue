import XCTest
import CoreGraphics
import AppKit
@testable import HueCore

final class IconRendererTests: XCTestCase {

    override func setUp() {
        TestLanguage.useEnglish()
        super.setUp()
        IconRenderer.useVision = false  // Keep results independent of the machine's Vision models.
        IconRenderer.engine = .hue  // ...and of whether Icon Composer is installed.
    }

    /// A synthetic full-bleed icon: blue squircle body with a white disc glyph, transparent margins.
    func makeIcon(size: Int = 512) -> CGImage {
        var bmp = Bitmap(width: size, height: size)
        bmp.withContext { ctx in
            let body = IconRenderer.bodyRect(size: size)
            ctx.addPath(IconRenderer.squirclePath(in: body))
            ctx.setFillColor(RGBA(hex: "#2f6fe4").cgColor); ctx.fillPath()
            ctx.setFillColor(RGBA.white.cgColor)
            ctx.fillEllipse(in: body.insetBy(dx: body.width * 0.28, dy: body.height * 0.28))
            // A semi-transparent stripe to exercise partial alpha.
            ctx.setFillColor(RGBA(1, 0.2, 0.2, 0.5).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size / 16))
        }
        return bmp.makeCGImage()
    }

    let allSettings: [IconSettings] = [
        .original,
        IconSettings(style: .tint, primary: RGBA(hex: "#ff7a59")),
        IconSettings(style: .monochrome),
        IconSettings(style: .duotone, primary: RGBA(hex: "#1d1f26"), secondary: RGBA(hex: "#d8dee9")),
        IconSettings(style: .glass, primary: .white),
        IconSettings(style: .clear, primary: .white),
        IconSettings(style: .clearDark, primary: .white),
        IconSettings(style: .tinted, primary: RGBA(hex: "#ffb340")),
        IconSettings(style: .dark),
    ]

    func testOutputSizeIs1024ForEveryStyle() {
        let src = makeIcon()
        for s in allSettings {
            let out = IconRenderer.render(src, settings: s)
            XCTAssertEqual(out.width, 1024, "\(s.style)")
            XCTAssertEqual(out.height, 1024, "\(s.style)")
        }
    }

    func testColorStylesPreserveAlphaExactly() {
        let src = makeIcon()
        let reference = Bitmap(cgImage: src, width: 1024, height: 1024)
        for s in allSettings where !s.style.usesPlate {
            let out = IconRenderer.renderBitmap(src, settings: s, size: 1024)
            var mismatches = 0
            for i in stride(from: 3, to: out.pixels.count, by: 4) where out.pixels[i] != reference.pixels[i] { mismatches += 1 }
            XCTAssertEqual(mismatches, 0, "\(s.style) changed alpha")
        }
    }

    func testGlassIsTransparentOutsideTheSquircleAndTranslucentInside() {
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .glass), size: 1024)
        XCTAssertEqual(out.alpha(x: 2, y: 2), 0)
        XCTAssertEqual(out.alpha(x: 1021, y: 1021), 0)
        // Plate background (away from the glyph) should be visible but not fully opaque.
        let a = out.alpha(x: 512, y: 160)
        XCTAssertGreaterThan(a, 100)
        XCTAssertLessThan(a, 255)
    }

    func testRenderingIsDeterministic() {
        let src = makeIcon()
        for s in allSettings {
            let a = IconRenderer.renderBitmap(src, settings: s, size: 1024)
            let b = IconRenderer.renderBitmap(src, settings: s, size: 1024)
            XCTAssertEqual(a.pixels, b.pixels, "\(s.style) is not deterministic")
        }
    }

    func testMonochromeHasNoSaturation() {
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .monochrome), size: 256)
        let c = out.color(x: 128, y: 64)  // On the blue body.
        XCTAssertEqual(c.r, c.g, accuracy: 0.02)
        XCTAssertEqual(c.g, c.b, accuracy: 0.03)
    }

    func testTintMapsWhiteToLightTintAndKeepsHue() {
        let tint = RGBA(hex: "#ff7a59")
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .tint, primary: tint), size: 256)
        let center = out.color(x: 128, y: 128)  // White glyph -> very light tint.
        XCTAssertGreaterThan(center.r, 0.95)
        XCTAssertGreaterThan(center.r, center.b)
    }

    func testDuotoneEndpoints() {
        let lo = RGBA(hex: "#102030"), hi = RGBA(hex: "#f0e0d0")
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .duotone, primary: lo, secondary: hi), size: 256)
        let center = out.color(x: 128, y: 128)
        XCTAssertEqual(center.r, hi.r, accuracy: 0.02)
        XCTAssertEqual(center.b, hi.b, accuracy: 0.02)
    }

    func testGlyphExtractionSeparatesFullBleedIcon() {
        let src = Bitmap(cgImage: makeIcon(), width: 1024, height: 1024)
        let (glyph, kind) = IconRenderer.extractGlyph(src)
        XCTAssertEqual(kind, .extracted)
        XCTAssertGreaterThan(glyph.alpha(x: 512, y: 512), 200)  // Disc kept.
        XCTAssertEqual(glyph.alpha(x: 250, y: 250), 0)  // Blue background removed.
    }

    func testDominantHue() {
        let h = IconRenderer.dominantHue(makeIcon())
        XCTAssertNotNil(h)
        XCTAssertEqual(h!, 0.61, accuracy: 0.05)  // #2f6fe4 is blue.
    }

    func testHexRoundTrip() {
        XCTAssertEqual(RGBA(hex: "#5b8def").hex, "#5b8def")
    }

    func testStoreRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = IconStore(directory: dir)
        store.records["/Applications/X.app"] = AppliedRecord(path: "/Applications/X.app", bundleID: "x", settings: IconSettings(style: .glass),
                                                             appliedAt: Date(timeIntervalSince1970: 0), originalPNG: "a.png",
                                                             hadCustomIcon: false, originalModificationDate: nil)
        try store.save()
        let reloaded = IconStore(directory: dir)
        XCTAssertEqual(reloaded.records["/Applications/X.app"]?.settings.style, .glass)
        try? FileManager.default.removeItem(at: dir)
    }

    func testClearRendersAWhiteGlyphOnATranslucentPlate() {
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .clear), size: 1024)
        XCTAssertEqual(out.alpha(x: 2, y: 2), 0)
        let center = out.color(x: 512, y: 520)  // The disc glyph, now frosted white.
        XCTAssertGreaterThan(min(center.r, center.g, center.b), 0.8)
        XCTAssertLessThan(abs(center.r - center.b), 0.08, "glyph should be neutral, not blue")
        let plate = out.color(x: 512, y: 160)
        XCTAssertLessThan(plate.a, 0.95)
    }

    // MARK: Liquid Glass modes keep real alpha

    /// Away from the glyph and the rim: (x, y) on the plate of the synthetic icon.
    let platePoint = (512, 200)
    let glyphPoint = (512, 512)

    func testClearPlateIsSeeThroughAndGlyphIsOpaque() {
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .clear), size: 1024)
        let plate = out.alpha(x: platePoint.0, y: platePoint.1)
        XCTAssertGreaterThan(plate, 5, "plate should still be faintly visible")
        XCTAssertLessThan(plate, 64, "plate must stay mostly transparent so the background shows through")
        let glyph = out.color(x: glyphPoint.0, y: glyphPoint.1)
        XCTAssertGreaterThan(glyph.a, 0.85)
        XCTAssertGreaterThan(min(glyph.r, glyph.g, glyph.b), 0.85, "glyph is frosted white")
        XCTAssertEqual(out.alpha(x: 2, y: 2), 0)
        // The rim is brighter at the top left than at the bottom right.
        let tl = out.color(x: 200, y: 200), br = out.color(x: 824, y: 824)
        XCTAssertGreaterThan(tl.a, br.a)
    }

    func testClearDarkAndDarkPlatesAreTranslucentDark() {
        let cd = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .clearDark), size: 1024)
        let a = cd.color(x: platePoint.0, y: platePoint.1)
        XCTAssertGreaterThan(a.a, 0.25); XCTAssertLessThan(a.a, 0.6)
        XCTAssertLessThan(a.r, 0.2)
        let d = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .dark), size: 1024)
        let p = d.color(x: platePoint.0, y: platePoint.1)
        XCTAssertGreaterThan(p.a, 0.6); XCTAssertLessThan(p.a, 0.95)
        XCTAssertLessThan(p.r, 0.25)
        XCTAssertGreaterThan(d.alpha(x: glyphPoint.0, y: glyphPoint.1), 240)
    }

    func testTintedGlyphTakesTheColor() {
        let tint = RGBA(hex: "#ffb340")
        let out = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .tinted, primary: tint), size: 1024)
        let g = out.color(x: glyphPoint.0, y: glyphPoint.1)
        XCTAssertGreaterThan(g.a, 0.85)
        XCTAssertGreaterThan(g.r - g.b, 0.4, "glyph should be amber")
        XCTAssertLessThan(out.alpha(x: platePoint.0, y: platePoint.1), 80)
    }

    func testDarkKeepsOriginalGlyphColorsAndLiftsBlack() {
        // A black glyph on white would vanish on the dark plate, so it is inverted to light gray.
        var bmp = Bitmap(width: 1024, height: 1024)
        bmp.withContext { ctx in
            ctx.addPath(IconRenderer.squirclePath(in: IconRenderer.bodyRect(size: 1024)))
            ctx.setFillColor(RGBA.white.cgColor); ctx.fillPath()
            ctx.setFillColor(RGBA.black.cgColor); ctx.fill(CGRect(x: 400, y: 400, width: 224, height: 224))
        }
        let out = IconRenderer.renderBitmap(bmp.makeCGImage(), settings: IconSettings(style: .dark), size: 1024)
        XCTAssertGreaterThan(out.color(x: 512, y: 512).r, 0.7)
        let blue = IconRenderer.renderBitmap(makeIcon(), settings: IconSettings(style: .dark), size: 1024)
        XCTAssertGreaterThan(blue.color(x: glyphPoint.0, y: glyphPoint.1).r, 0.9, "white disc stays white")
    }

    func testIconImageCarriesAlphaAtEverySize() throws {
        let rendered = IconRenderer.render(makeIcon(), settings: IconSettings(style: .clear))
        let image = IconApplier.iconImage(rendered)
        let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        XCTAssertEqual(reps.map(\.pixelsWide).sorted(), IconApplier.iconPixelSizes)
        for rep in reps {
            XCTAssertTrue(rep.hasAlpha, "\(rep.pixelsWide)px lost alpha")
            let n = rep.pixelsWide
            let plate = rep.colorAt(x: n / 2, y: n * 200 / 1024)!.alphaComponent
            let glyph = rep.colorAt(x: n / 2, y: n / 2)!.alphaComponent
            XCTAssertLessThan(plate, 0.3, "\(n)px plate")
            XCTAssertGreaterThan(glyph, 0.8, "\(n)px glyph")
        }
    }

    func testSetIconOnAFolderPreservesAlpha() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-alpha-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let rendered = IconRenderer.render(makeIcon(), settings: IconSettings(style: .clear))
        XCTAssertTrue(NSWorkspace.shared.setIcon(IconApplier.iconImage(rendered), forFile: dir.path, options: []))
        XCTAssertTrue(IconApplier.hasCustomIcon(dir.path))
        let back = Bitmap(cgImage: NSWorkspace.shared.icon(forFile: dir.path).squareCGImage(size: 1024), width: 1024, height: 1024)
        XCTAssertLessThan(back.alpha(x: platePoint.0, y: platePoint.1), 64, "plate became opaque in the written icon")
        XCTAssertGreaterThan(back.alpha(x: glyphPoint.0, y: glyphPoint.1), 200)
    }

    func testRenamedThemesStillResolve() {
        XCTAssertEqual(Theme.named("glass")?.id, "metal")
        XCTAssertEqual(Theme.named("tinted-glass")?.id, "tinted")
        XCTAssertEqual(IconStyle.glass.label, "Metal")
        XCTAssertEqual(IconStyle(rawValue: "clear-dark"), .clearDark)
    }

    func testGlyphEdgesCarryNoBackgroundHalo() {
        let src = Bitmap(cgImage: makeIcon(), width: 1024, height: 1024)
        let (glyph, _) = IconRenderer.extractGlyph(src, vision: false)
        var partial = 0, tinted = 0
        for y in 300..<724 { for x in 300..<724 {
            let a = glyph.alpha(x: x, y: y)
            guard a > 20 && a < 235 else { continue }
            partial += 1
            let c = glyph.color(x: x, y: y)
            if c.b - c.r > 0.12 { tinted += 1 }  // Blue background leaking into the white disc's edge.
        }}
        XCTAssertGreaterThan(partial, 50, "edge should stay anti-aliased")
        XCTAssertLessThan(Double(tinted) / Double(partial), 0.05)
    }

    func testStyleCodableKeepsOldFiles() throws {
        let json = #"{"style":"glass","primary":{"r":1,"g":1,"b":1,"a":1},"secondary":{"r":0,"g":0,"b":0,"a":1}}"#
        let s = try JSONDecoder().decode(IconSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.style, .glass)
    }
}
