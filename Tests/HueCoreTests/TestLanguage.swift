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
            if let lproj = src.url(forResource: lang, withExtension: "lproj") {
                try? FileManager.default.copyItem(at: lproj, to: res.appendingPathComponent("\(lang).lproj"))
            }
            let plist: [String: Any] = ["CFBundleIdentifier": "hue.tests.l10n.\(lang)", "CFBundleDevelopmentRegion": lang,
                                        "CFBundlePackageType": "BNDL"]
            (plist as NSDictionary).write(to: root.appendingPathComponent("Contents/Info.plist"), atomically: true)
        }
        return Bundle(url: root)!
    }

    static let english = bundle(only: "en")

    static func useEnglish() { HueL10n.bundle = english }
}
