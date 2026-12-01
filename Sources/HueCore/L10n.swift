import Foundation

/// Where Hue's translations live, and a short way to look one up.
///
/// The strings are in `Sources/HueCore/Localizable.xcstrings` (English is the base language).
/// `scripts/compile-strings.sh` compiles it into `Sources/HueCore/Resources/*.lproj`, which SwiftPM bundles as
/// `Hue_HueCore.bundle`; `scripts/make-app.sh` and `scripts/make-saver.sh` copy the `.lproj` folders into Hue.app
/// and Hue.saver, so SwiftUI's `Text("…")` (which reads `Bundle.main`) and `L("…")` find the same strings.
/// See docs/TRANSLATIONS.md.
public enum HueL10n {
    /// The bundle `L(_:)` reads. The screen saver sets this to its own bundle, because its `Bundle.main` is
    /// Apple's screen saver host.
    nonisolated(unsafe) public static var bundle: Bundle = resolve() { didSet { locale = locale(for: bundle) } }

    /// The language the strings come from, so plurals follow that language's rules (not the region's).
    nonisolated(unsafe) static var locale: Locale = locale(for: bundle)

    static func locale(for bundle: Bundle) -> Locale {
        Locale(identifier: bundle.preferredLocalizations.first ?? "en")
    }

    /// The languages Hue ships, besides English.
    public static let languages = ["ja", "zh-Hans", "zh-Hant", "ko", "es", "fr", "de", "pt-BR"]

    private final class Marker {}

    /// Hue.app carries the strings itself. Development builds (`swift run`, tests) find SwiftPM's resource
    /// bundle next to the executable instead. Falls back to the main bundle (English) when neither is there.
    static func resolve() -> Bundle {
        if Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "ja") != nil {
            return .main
        }
        let name = "Hue_HueCore.bundle"
        var dirs: [URL] = [Bundle.main.resourceURL, Bundle.main.bundleURL, Bundle(for: Marker.self).resourceURL,
                           Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()].compactMap { $0 }
        if let exe = Bundle.main.executableURL { dirs.append(exe.resolvingSymlinksInPath().deletingLastPathComponent()) }
        for dir in dirs {
            if let b = Bundle(url: dir.appendingPathComponent(name)) { return b }
        }
        return .main
    }
}

/// A localized UI string from Hue's string catalog. Interpolations become format specifiers in the key:
/// `L("Apply to \(n) apps")` looks up "Apply to %lld apps" (Int → %lld, String → %@).
public func L(_ value: String.LocalizationValue) -> String {
    String(localized: value, bundle: HueL10n.bundle, locale: HueL10n.locale)
}

/// A localized string whose English text is ambiguous on its own (e.g. the weather “Clear” vs the Clear style),
/// so it gets its own key.
public func L(key: StaticString, _ english: String.LocalizationValue) -> String {
    String(localized: key, defaultValue: english, bundle: HueL10n.bundle, locale: HueL10n.locale)
}
