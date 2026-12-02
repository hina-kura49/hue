import XCTest
import AppKit
@testable import HueCore

final class PhotoGlassTests: XCTestCase {
    override func setUp() { IconRenderer.useVision = false }
    override func tearDown() { IconRenderer.useVision = true }

    // MARK: Palette

    func testPaletteIsDeterministic() {
        for kind in SamplePhotos.Kind.allCases {
            let photo = SamplePhotos.render(kind, width: 640, height: 240)
            let a = Palette.extract(photo, count: 5), b = Palette.extract(photo, count: 5)
            XCTAssertEqual(a, b, "\(kind)")
            XCTAssertEqual(a.count, 5)
            // A fresh decode of the same picture gives the same colors too.
            let copy = Bitmap(cgImage: photo, width: photo.width, height: photo.height).makeCGImage()
            XCTAssertEqual(Palette.extract(copy, count: 5), a)
        }
    }

    func testPaletteFindsTheMainColors() {
        var bmp = Bitmap(width: 100, height: 100)
        bmp.withContext { ctx in
            ctx.setFillColor(RGBA(hex: "#d03030").cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 70, height: 100))
            ctx.setFillColor(RGBA(hex: "#2040c0").cgColor); ctx.fill(CGRect(x: 70, y: 0, width: 30, height: 100))
        }
        let p = Palette.swatches(bmp.makeCGImage(), count: 3)
        func near(_ a: RGBA, _ hex: String) -> Bool { let b = RGBA(hex: hex); return max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) < 0.04 }
        XCTAssertTrue(p.first.map { near($0.color, "#d03030") } ?? false, "\(p)")  // Most common first.
        XCTAssertTrue(p.contains { near($0.color, "#2040c0") }, "\(p)")
        XCTAssertEqual(p.map(\.share).reduce(0, +), 1, accuracy: 1e-9)
    }

    func testPhotoThemeExportsOnlyThePaletteUnlessAsked() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-photo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let images = CustomImageStore(directory: dir.appendingPathComponent("images"))
        let photo = SamplePhotos.render(.dusk, width: 320, height: 120)
        let file = try images.store(photo, maxPixels: 512)
        let theme = PhotoTheme.make(name: "Dusk", palette: Palette.extract(photo, count: 4), photoFile: file)
        XCTAssertEqual(theme.palette.count, 4)
        let plain = try theme.exported(includePhoto: false, images: images)
        let plainObj = try XCTUnwrap(JSONSerialization.jsonObject(with: plain) as? [String: Any])
        XCTAssertNil(plainObj["photo"]); XCTAssertNil(plainObj["photoFile"])
        let withPhoto = try theme.exported(includePhoto: true, images: images)
        XCTAssertGreaterThan(withPhoto.count, plain.count + 1000)
        let decoded = try PhotoTheme.decode(plain)
        XCTAssertEqual(decoded.palette, theme.palette)
        XCTAssertEqual(decoded.settings(.clearTinted).style, .tinted)
        XCTAssertEqual(PhotoTheme.parseThemeID(theme.themeID(.duotone))?.variant, .duotone)
        // Stored themes come back by id.
        let store = PhotoThemeStore(directory: dir.appendingPathComponent("themes"))
        let imported = try store.importFile(withPhoto, images: images)
        XCTAssertNotNil(imported.photoFile)
        XCTAssertEqual(store.theme(id: theme.id)?.name, "Dusk")
        XCTAssertThrowsError(try PhotoTheme.decode(Data(#"{"format":"hue-photo-theme"}"#.utf8)))
    }

    // MARK: Mosaic

    func testMosaicSlicesAreContiguousSquares() {
        for (w, h, n) in [(1600, 600, 8), (600, 1600, 5), (1000, 100, 10), (999, 333, 7), (4000, 300, 13)] {
            let crop = Mosaic.cropRect(imageWidth: w, imageHeight: h, count: n)
            let s = Mosaic.slices(imageWidth: w, imageHeight: h, count: n)
            XCTAssertEqual(s.count, n)
            XCTAssertEqual(s.first?.minX, crop.minX.rounded())
            XCTAssertEqual(s.last?.maxX, crop.maxX.rounded())
            for i in 1..<n { XCTAssertEqual(s[i].minX, s[i - 1].maxX, "gap between \(i - 1) and \(i)") }
            for r in s {
                XCTAssertEqual(r.height, crop.height)
                XCTAssertEqual(r.width, r.height, accuracy: 1.5, "slice should be square for \(w)x\(h)/\(n)")
                XCTAssertGreaterThanOrEqual(r.minX, 0); XCTAssertLessThanOrEqual(r.maxX, CGFloat(w))
                XCTAssertGreaterThanOrEqual(r.minY, 0); XCTAssertLessThanOrEqual(r.maxY, CGFloat(h))
            }
        }
        let photo = SamplePhotos.render(.lagoon, width: 800, height: 100)
        XCTAssertEqual(Mosaic.slice(photo, index: 3, count: 8)?.width, 100)
        XCTAssertNil(Mosaic.slice(photo, index: 8, count: 8))
    }

    func testMosaicRenderShowsThePhotoSliceUnderAWhiteGlyph() {
        let icon = Bitmap(cgImage: SampleIcons.render(SampleIcons.all[1], size: 256), width: 256, height: 256)
        var red = Bitmap(width: 64, height: 64)
        red.withContext { $0.setFillColor(RGBA(1, 0, 0).cgColor); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        let out = IconRenderer.liquid(source: icon, mode: .clearLight, color: .white, plateImage: red.makeCGImage())
        let corner = out.color(x: 50, y: 128)  // Plate, away from the glyph.
        XCTAssertGreaterThan(corner.a, 0.95)
        XCTAssertGreaterThan(corner.r, 0.6); XCTAssertLessThan(corner.g, 0.45)
        let center = out.color(x: 128, y: 120)  // On the kite glyph: white glass.
        XCTAssertGreaterThan(min(center.r, center.g, center.b), 0.8)
    }

    func testDockOrderParsesPersistentApps() {
        let raw: [Any] = [
            ["tile-data": ["bundle-identifier": "com.example.b", "file-data": ["_CFURLString": "file:///Applications/B.app/"]]],
            ["tile-data": ["file-data": ["_CFURLString": "file:///Applications/My%20App.app/"]]],
            ["tile-type": "spacer-tile", "tile-data": [String: Any]()],
        ]
        let tiles = DockOrder.parse(raw)
        XCTAssertEqual(tiles, [DockOrder.Tile(bundleID: "com.example.b", path: "/Applications/B.app"),
                               DockOrder.Tile(bundleID: nil, path: "/Applications/My App.app")])
        let apps = ["A", "B", "My App", "C"].map {
            AppEntry(path: "/Applications/\($0).app", name: $0, bundleID: "com.example.\($0.lowercased())", access: .writable, isAppStore: false)
        }
        let (dock, rest) = DockOrder.order(apps, tiles: tiles)
        XCTAssertEqual(dock.map(\.name), ["B", "My App"])
        XCTAssertEqual(rest.map(\.name), ["A", "C"])
        XCTAssertEqual(DockOrder.parse("nonsense"), [])
    }

    // MARK: Materials

    /// Every material keeps the plate translucent so the desktop shows through, and leaves the outside clear.
    func testMaterialsKeepAlpha() {
        let photo = SamplePhotos.render(.bloom, width: 400, height: 400)
        for sample in SampleIcons.all.prefix(3) {
            let icon = Bitmap(cgImage: SampleIcons.render(sample, size: 256), width: 256, height: 256)
            for mode in [IconRenderer.LiquidMode.clearLight, .clearDark, .tinted] {
                for material in GlassMaterial.allCases {
                    let out = IconRenderer.liquid(source: icon, mode: mode, color: RGBA(hex: "#ffb340"), material: material,
                                                  photo: material == .photo ? photo : nil)
                    // Average alpha over a plate area away from the glyph (left side, mid height).
                    var sum = 0.0, n = 0.0
                    for y in 110..<146 { for x in 34..<50 { sum += Double(out.alpha(x: x, y: y)) / 255; n += 1 } }
                    let plateAlpha = sum / n
                    XCTAssertLessThan(plateAlpha, 0.8, "\(sample.name) \(mode) \(material) plate is too opaque")
                    XCTAssertGreaterThan(plateAlpha, 0.02, "\(sample.name) \(mode) \(material) plate vanished")
                    XCTAssertLessThan(out.alpha(x: 2, y: 2), 40, "\(material) outside the plate")
                }
            }
        }
    }

    func testMaterialsChangeThePicture() {
        let icon = Bitmap(cgImage: SampleIcons.render(SampleIcons.all[2], size: 128), width: 128, height: 128)
        let base = IconRenderer.liquid(source: icon, mode: .clearLight, color: .white)
        for m in [GlassMaterial.fluted, .prism, .dew] {
            XCTAssertNotEqual(IconRenderer.liquid(source: icon, mode: .clearLight, color: .white, material: m), base, "\(m)")
            // And it is deterministic.
            XCTAssertEqual(IconRenderer.liquid(source: icon, mode: .clearLight, color: .white, material: m),
                           IconRenderer.liquid(source: icon, mode: .clearLight, color: .white, material: m))
        }
    }

    func testSettingsWithoutNewFieldsStillDecode() throws {
        let old = #"{"style":"clear","primary":{"r":1,"g":1,"b":1,"a":1},"secondary":{"r":1,"g":1,"b":1,"a":1}}"#
        let s = try JSONDecoder().decode(IconSettings.self, from: Data(old.utf8))
        XCTAssertNil(s.tuning); XCTAssertNil(s.material); XCTAssertNil(s.mosaic)
        XCTAssertEqual(Theme.named("glass-fluted")?.make(SampleIcons.render(SampleIcons.all[0], size: 64)).material, .fluted)
    }

    /// "Make everything glass" theme names say glass once ("Photo glass", not "Photo glass glass").
    func testGlassThemeNamesDoNotRepeatGlass() {
        TestLanguage.useEnglish()
        XCTAssertEqual(GlassMaterial.allCases.map { Theme.glass($0).name },
                       ["Frosted glass", "Fluted glass", "Prism glass", "Dew glass", "Photo glass"])
        HueL10n.bundle = TestLanguage.bundle(only: "ja")
        defer { TestLanguage.useEnglish() }
        XCTAssertEqual(Theme.glass(.photo).name, "写真ガラス")
        XCTAssertEqual(Theme.glass(.frosted).name, "すりガラス")
    }
}
