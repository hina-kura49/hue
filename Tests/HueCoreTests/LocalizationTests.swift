import XCTest
@testable import HueCore

/// Every string in the catalog must have a translation for every shipped language, with the same placeholders.
final class LocalizationTests: XCTestCase {
    private struct Catalog: Decodable {
        struct Unit: Decodable { let state: String; let value: String }
        struct Variations: Decodable { let plural: [String: Localization]? }
        final class Localization: Decodable {
            let stringUnit: Unit?
            let variations: Variations?
        }
        struct Entry: Decodable { let localizations: [String: Localization]? }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/HueCore/Localizable.xcstrings")

    private func loadCatalog() throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: Self.catalogURL))
    }

    /// All values of one localization: the plain value, or every plural form.
    private func values(_ loc: Catalog.Localization?) -> [String: String] {
        guard let loc else { return [:] }
        if let u = loc.stringUnit { return ["": u.value] }
        return (loc.variations?.plural ?? [:]).reduce(into: [:]) { out, kv in
            if let v = kv.value.stringUnit?.value { out[kv.key] = v }
        }
    }

    /// Format placeholders, ignoring positions (%1$@ counts as %@) and literal %%.
    static func placeholders(_ s: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"%(?:\d+\$)?(@|lld|ld|d|lf|f|g)"#)
        let t = s.replacingOccurrences(of: "%%", with: "")
        return re.matches(in: t, range: NSRange(t.startIndex..., in: t)).map { (t as NSString).substring(with: $0.range(at: 1)) }.sorted()
    }

    func testEveryKeyIsTranslatedIntoEveryLanguage() throws {
        let catalog = try loadCatalog()
        XCTAssertEqual(catalog.sourceLanguage, "en")
        XCTAssertGreaterThan(catalog.strings.count, 300)
        var problems: [String] = []
        for (key, entry) in catalog.strings.sorted(by: { $0.key < $1.key }) {
            let english = values(entry.localizations?["en"])
            let englishOther = english["other"] ?? english[""] ?? key
            for lang in HueL10n.languages {
                let v = values(entry.localizations?[lang])
                guard let main = v[""] ?? v["other"], !main.trimmingCharacters(in: .whitespaces).isEmpty else {
                    problems.append("\(lang): missing “\(key)”"); continue
                }
                if Self.placeholders(main) != Self.placeholders(englishOther) {
                    problems.append("\(lang): placeholders differ in “\(key)”: \(main)")
                }
                if english["one"] != nil, ["es", "fr", "de", "pt-BR"].contains(lang), v["one"] == nil {
                    problems.append("\(lang): no singular form for “\(key)”")
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.prefix(30).joined(separator: "\n"))
    }

    func testPluralKeysHaveEnglishSingular() throws {
        let catalog = try loadCatalog()
        let plural = catalog.strings.filter { values($0.value.localizations?["en"])["one"] != nil }
        XCTAssertTrue(plural.keys.contains("Apply to %lld apps"))
        XCTAssertGreaterThan(plural.count, 10)
    }

    /// The compiled bundle carries every language, and a plural lookup works in English and Japanese.
    func testCompiledStringsLoad() throws {
        let bundle = HueL10n.resolve()
        for lang in ["en"] + HueL10n.languages {
            XCTAssertNotNil(TestLanguage.lprojURL(in: bundle, lang), "no \(lang).lproj in \(bundle.bundlePath)")
        }
        let en = TestLanguage.english
        XCTAssertEqual(String(localized: "Apply to \(1) apps", bundle: en, locale: Locale(identifier: "en")), "Apply to 1 app")
        XCTAssertEqual(String(localized: "Apply to \(3) apps", bundle: en, locale: Locale(identifier: "en")), "Apply to 3 apps")
        let ja = TestLanguage.bundle(only: "ja")
        XCTAssertEqual(String(localized: "Apply to \(3) apps", bundle: ja), "3個のアプリに適用")
        XCTAssertNotEqual(String(localized: "Restore original", bundle: ja), "Restore original")
    }

    /// The checked-in .lproj files must be compiled from the current catalog (run scripts/compile-strings.sh).
    func testCompiledFilesMatchTheCatalog() throws {
        let catalog = try loadCatalog()
        let resources = Self.catalogURL.deletingLastPathComponent().appendingPathComponent("Resources")
        var stale: [String] = []
        for lang in ["en"] + HueL10n.languages {
            let dir = resources.appendingPathComponent("\(lang).lproj")
            let strings = NSDictionary(contentsOf: dir.appendingPathComponent("Localizable.strings")) as? [String: String] ?? [:]
            let dict = NSDictionary(contentsOf: dir.appendingPathComponent("Localizable.stringsdict")) as? [String: [String: Any]] ?? [:]
            for (key, entry) in catalog.strings {
                let v = values(entry.localizations?[lang])
                if let plain = v[""] {
                    if strings[key] != plain { stale.append("\(lang): \(key)") }
                } else if let other = v["other"] {
                    let forms = dict[key]?.values.compactMap { $0 as? [String: String] }.first
                    if forms?["other"] != other { stale.append("\(lang): \(key)") }
                }
            }
        }
        XCTAssertTrue(stale.isEmpty, "Run ./scripts/compile-strings.sh. Out of date:\n" + stale.prefix(10).joined(separator: "\n"))
    }
}
