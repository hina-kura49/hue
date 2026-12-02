import XCTest
import AppKit
@testable import HueCore

final class RecipeTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        IconRenderer.useVision = false
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("hue-recipes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        IconRenderer.useVision = true
    }

    let valid = """
    {
      "schema": 1,
      "bundleID": "com.example.Notes",
      "name": "Notes",
      "author": "kura",
      "minHueVersion": "1.1.0",
      "revision": 3,
      "notes": "The white page is the glyph.",
      "glyph": { "source": "color", "color": "#FFFFFF", "tolerance": 0.2, "threshold": 0.3, "inset": 0.04,
                 "padding": 0.08, "invert": false, "region": { "x": 0.1, "y": 0.1, "width": 0.8, "height": 0.8 } },
      "recommended": { "style": "clear", "theme": "clear", "material": "fluted" },
      "styles": { "tinted": { "color": "#FFB340", "glyph": { "padding": 0.12 } }, "clear-dark": { "material": "dew" } }
    }
    """

    func testValidRecipeDecodesAndMergesStyleTuning() throws {
        let r = try Recipe.decode(Data(valid.utf8))
        XCTAssertEqual(r.bundleID, "com.example.Notes")
        XCTAssertEqual(r.glyph?.source, .color)
        XCTAssertEqual(r.recommended?.material, .fluted)
        XCTAssertEqual(r.tuning(for: .tinted).padding, 0.12)
        XCTAssertEqual(r.tuning(for: .tinted).color, "#FFFFFF")  // Inherited from the base glyph.
        XCTAssertEqual(r.tuning(for: .clear).padding, 0.08)
        XCTAssertEqual(r.tweak(for: .clearDark)?.material, .dew)
        // Round trip through Hue's own encoder stays valid.
        XCTAssertNoThrow(try Recipe.decode(r.encoded()))
    }

    func assertInvalid(_ json: String, contains needle: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try Recipe.decode(Data(json.utf8)), file: file, line: line) { error in
            guard let f = error as? RecipeValidator.Failure else { return XCTFail("wrong error \(error)", file: file, line: line) }
            XCTAssertTrue(f.problems.contains { $0.contains(needle) }, "\(f.problems)", file: file, line: line)
        }
    }

    func testInvalidRecipesAreRejected() {
        assertInvalid(#"{"schema": 1}"#, contains: "bundleID is required")
        assertInvalid(#"{"schema": 2, "bundleID": "com.a.b"}"#, contains: "schema must be 1")
        assertInvalid(#"{"schema": 1, "bundleID": "../../etc"}"#, contains: "bundleID")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "script": "rm -rf /"}"#, contains: "unknown key script")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"threshold": 3}}"#, contains: "glyph.threshold")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"threshold": true}}"#, contains: "glyph.threshold")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"color": "red"}}"#, contains: "glyph.color")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"source": "javascript"}}"#, contains: "glyph.source")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"invert": 1}}"#, contains: "invert")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"region": {"x": 0.5, "y": 0, "width": 0.8, "height": 1}}}"#,
                      contains: "wider")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "glyph": {"image": "data:image/png;base64,AAAA"}}"#, contains: "unknown key glyph.image")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "styles": {"neon": {}}}"#, contains: "styles.neon")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "recommended": {"material": "lava"}}"#, contains: "recommended.material")
        assertInvalid(#"{"schema": 1, "bundleID": "com.a.b", "minHueVersion": "latest"}"#, contains: "minHueVersion")
        assertInvalid("[1, 2]", contains: "not a JSON object")
        let huge = #"{"schema": 1, "bundleID": "com.a.b", "notes": ""# + String(repeating: "x", count: 40_000) + #""}"#
        assertInvalid(huge, contains: "larger than")
    }

    /// The validator and docs/recipes.schema.json must describe the same format.
    func testSchemaFileMatchesValidator() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/recipes.schema.json")
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let props = try XCTUnwrap(schema["properties"] as? [String: Any])
        XCTAssertEqual(Set(props.keys), RecipeValidator.topKeys)
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        let defs = try XCTUnwrap(schema["$defs"] as? [String: Any])
        let glyph = try XCTUnwrap(defs["glyph"] as? [String: Any])
        let gp = try XCTUnwrap(glyph["properties"] as? [String: Any])
        XCTAssertEqual(Set(gp.keys), RecipeValidator.glyphKeys)
        for (key, range) in RecipeValidator.ranges {
            let p = try XCTUnwrap(gp[key] as? [String: Any], key)
            XCTAssertEqual(p["minimum"] as? Double, range.lowerBound, key)
            XCTAssertEqual(p["maximum"] as? Double, range.upperBound, key)
        }
        let source = try XCTUnwrap((gp["source"] as? [String: Any])?["enum"] as? [String])
        XCTAssertEqual(Set(source), Set(GlyphTuning.Source.allCases.map(\.rawValue)))
        let material = try XCTUnwrap((defs["material"] as? [String: Any])?["enum"] as? [String])
        XCTAssertEqual(Set(material), Set(GlassMaterial.allCases.map(\.rawValue)))
        let style = try XCTUnwrap((defs["style"] as? [String: Any])?["enum"] as? [String])
        XCTAssertEqual(Set(style), Set(IconStyle.allCases.map(\.rawValue)))
        let tweak = try XCTUnwrap((defs["styleTweak"] as? [String: Any])?["properties"] as? [String: Any])
        XCTAssertEqual(Set(tweak.keys), RecipeValidator.tweakKeys)
        let rec = try XCTUnwrap((props["recommended"] as? [String: Any])?["properties"] as? [String: Any])
        XCTAssertEqual(Set(rec.keys), RecipeValidator.recommendedKeys)
    }

    func testStoreInstallDisableRemove() throws {
        let store = RecipeStore(directory: dir)
        let r = try store.install(Data(valid.utf8), origin: "file")
        XCTAssertEqual(store.activeRecipe(for: r.bundleID)?.revision, 3)
        store.setDisabled(r.bundleID, true)
        XCTAssertNil(store.activeRecipe(for: r.bundleID))
        XCTAssertNotNil(store.installedRecipe(for: r.bundleID))
        // Persisted across instances.
        let again = RecipeStore(directory: dir)
        XCTAssertTrue(again.isDisabled(r.bundleID))
        XCTAssertEqual(again.origin(of: r.bundleID), "file")
        again.remove(r.bundleID)
        XCTAssertNil(again.installedRecipe(for: r.bundleID))
        XCTAssertTrue(RecipeStore(directory: dir).installed.isEmpty)
    }

    func testRecipeForNewerHueIsRefused() {
        let store = RecipeStore(directory: dir)
        let json = #"{"schema": 1, "bundleID": "com.a.b", "minHueVersion": "99.0"}"#
        XCTAssertThrowsError(try store.install(Data(json.utf8), origin: "file"))
        XCTAssertEqual(HueVersion.compare("1.10.0", "1.9.2"), .orderedDescending)
        XCTAssertTrue(HueVersion.supports("1.1", current: "1.1.0"))
    }

    func testIndexDropsUnsafeEntriesAndChecksumsRecipes() async throws {
        let recipeData = Data(valid.utf8)
        let recipesDir = dir.appendingPathComponent("recipes")
        try FileManager.default.createDirectory(at: recipesDir, withIntermediateDirectories: true)
        try recipeData.write(to: recipesDir.appendingPathComponent("com.example.Notes.json"))
        func entry(_ path: String, sha: String) -> RecipeIndex.Entry {
            RecipeIndex.Entry(bundleID: "com.example.Notes", name: "Notes", author: nil, notes: nil, revision: 3, path: path,
                              sha256: sha, bytes: recipeData.count, minHueVersion: nil, recommendedStyle: nil)
        }
        let good = entry("recipes/com.example.Notes.json", sha: RecipeCatalog.sha256(recipeData))
        let index = RecipeIndex(recipes: [good, entry("../secrets.json", sha: good.sha256), entry("/etc/passwd.json", sha: good.sha256),
                                          entry("https://evil.example/x.json", sha: good.sha256)])
        let indexURL = dir.appendingPathComponent("index.json")
        try JSONEncoder().encode(index).write(to: indexURL)
        let (decoded, _) = try await RecipeCatalog.fetchIndex(indexURL)
        XCTAssertEqual(decoded.recipes.map(\.path), ["recipes/com.example.Notes.json"])
        let data = try await RecipeCatalog.fetchRecipe(good, indexURL: indexURL)
        XCTAssertEqual(data, recipeData)
        var bad = good; bad.sha256 = String(repeating: "0", count: 64)
        do { _ = try await RecipeCatalog.fetchRecipe(bad, indexURL: indexURL); XCTFail("checksum ignored") } catch {}
        XCTAssertFalse(RecipeCatalog.isAllowed(URL(string: "http://example.com/index.json")!))
    }

    /// An icon whose background is too busy for automatic separation: a recipe that says "the glyph is white"
    /// separates it and raises the glass quality above the threshold.
    func testRecipeTuningImprovesGlassQuality() {
        var bmp = Bitmap(width: 256, height: 256)
        bmp.withContext { ctx in
            let body = IconRenderer.bodyRect(size: 256)
            ctx.addPath(IconRenderer.squirclePath(in: body)); ctx.clip()
            // Four strong colors: no smooth background model fits.
            for (i, hex) in ["#e5484d", "#30a46c", "#0090ff", "#ffb224"].enumerated() {
                ctx.setFillColor(RGBA(hex: hex).cgColor)
                ctx.fill(CGRect(x: body.minX + CGFloat(i % 2) * body.width / 2, y: body.minY + CGFloat(i / 2) * body.height / 2,
                                width: body.width / 2, height: body.height / 2))
            }
            ctx.setFillColor(RGBA.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: 88, y: 88, width: 80, height: 80))
        }
        let icon = bmp.makeCGImage()
        let auto = GlassQuality.assess(icon, vision: false)
        let tuned = GlassQuality.assess(icon, vision: false, tuning: GlyphTuning(source: .color, color: "#ffffff"))
        XCTAssertTrue(auto.isLow, "\(auto)")
        XCTAssertFalse(tuned.isLow, "\(tuned)")
        XCTAssertGreaterThan(tuned.score, auto.score)
        XCTAssertEqual(tuned.method, "recipe")
    }

    func testRegionAndInvertShapeTheGlyph() {
        let icon = SampleIcons.render(SampleIcons.all[0], size: 128)
        let src = Bitmap(cgImage: icon, width: 128, height: 128)
        let (left, _) = IconRenderer.extractGlyph(src, vision: false,
                                                  tuning: GlyphTuning(region: .init(x: 0, y: 0, width: 0.5, height: 1)))
        // Only the left half counts, and that part is centered on the canvas.
        var minX = 128, maxX = -1
        for y in 0..<128 { for x in 0..<128 where left.alpha(x: x, y: y) > 8 { minX = min(minX, x); maxX = max(maxX, x) } }
        XCTAssertGreaterThan(maxX, minX)
        XCTAssertEqual(Double(minX + maxX) / 2, 63.5, accuracy: 3)
        let (inv, kind) = IconRenderer.extractGlyph(src, vision: false, tuning: GlyphTuning(invert: true))
        XCTAssertEqual(kind, .tuned)
        XCTAssertGreaterThan(inv.alpha(x: 24, y: 24), 128)  // The plate area is now glyph.
    }
}
