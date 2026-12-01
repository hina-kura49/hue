import Foundation
@testable import HueCore

/// Tests compare against English text, whatever language the Mac running them uses: this builds a copy of the
/// strings bundle that only contains one language and points `HueL10n.bundle` at it.
enum TestLanguage {
    static func bundle(only lang: String) -> Bundle {
        let src = HueL10n.resolve()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hue-l10n-\(lang)-\(ProcessInfo.processInfo.processIdentifier).bundle")
        let res = root.appendingPathComponent("Contents/Resources", isDirectory: true)
        if !FileManager.default.fileExists(atPath: res.path) {
            try? FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
            if let lproj = lprojURL(in: src, lang) {
                try? FileManager.default.copyItem(at: lproj, to: res.appendingPathComponent("\(lang).lproj"))
            }
            let plist: [String: Any] = ["CFBundleIdentifier": "hue.tests.l10n.\(lang)", "CFBundleDevelopmentRegion": lang,
                                        "CFBundlePackageType": "BNDL"]
            (plist as NSDictionary).write(to: root.appendingPathComponent("Contents/Info.plist"), atomically: true)
        }
        return Bundle(url: root)!
    }

    static let english = bundle(only: "en")

    /// SwiftPM's native build system lowercases folder names (zh-hans.lproj), so look them up case-insensitively.
    static func lprojURL(in bundle: Bundle, _ lang: String) -> URL? {
        guard let res = bundle.resourceURL,
              let items = try? FileManager.default.contentsOfDirectory(at: res, includingPropertiesForKeys: nil) else { return nil }
        return items.first { $0.lastPathComponent.lowercased() == "\(lang).lproj".lowercased() }
    }

    static func useEnglish() { HueL10n.bundle = english }
}
