import Foundation

// Pure helpers behind Hue's buttons: accessible fill colors and the reasons an action is unavailable.
// Kept out of the UI layer so they can be unit-tested.

public extension RGBA {
    /// WCAG relative luminance (sRGB).
    var relativeLuminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio (1...21).
    func contrastRatio(with other: RGBA) -> Double {
        let a = relativeLuminance, b = other.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// HSB saturation (0...1).
    var saturation: Double {
        let mx = max(r, g, b), mn = min(r, g, b)
        return mx <= 0 ? 0 : (mx - mn) / mx
    }

    /// A fill for a primary button with `text` on it: the color itself, darkened just enough to reach `minimum`
    /// contrast. Near-gray colors (Mono, Metal) would turn into a gray that reads as disabled, so they use
    /// `fallback` instead.
    func accessibleFill(for text: RGBA = .white, minimum: Double = 4.5, fallback: RGBA) -> RGBA {
        var c = saturation < 0.18 ? fallback : withAlpha(1)
        var steps = 0
        while c.contrastRatio(with: text) < minimum && steps < 40 {
            c = c.scaled(0.94)
            steps += 1
        }
        return c
    }
}

/// Whether the main "Apply" action can run, and if not, why and what fixes it.
public enum ApplyAvailability: Equatable, Sendable {
    /// Ready to write `count` icons (`needsPassword` of them through the administrator prompt; 0 when the
    /// privileged helper is installed, because it changes system-owned apps without a password).
    case ready(count: Int, needsPassword: Int)
    /// Nothing is checked or previewed yet.
    case nothingChecked
    /// Every checked app is blocked by App Management; granting the permission fixes it.
    case needsAppManagement(count: Int)

    public static func evaluate(apps: [AppEntry], checked: Set<String>, appManagementAllowed: Bool,
                                helperInstalled: Bool = false) -> ApplyAvailability {
        let targets = apps.filter { checked.contains($0.path) && $0.access.isChangeable }
        guard !targets.isEmpty else { return .nothingChecked }
        let blocked = targets.filter { $0.access == .protected && !appManagementAllowed }
        if blocked.count == targets.count { return .needsAppManagement(count: blocked.count) }
        let needsPassword = helperInstalled ? 0 : targets.filter(\.access.needsAdmin).count
        return .ready(count: targets.count - blocked.count, needsPassword: needsPassword)
    }

    public var isReady: Bool { if case .ready = self { return true }; return false }

    /// Button title.
    public var title: String {
        switch self {
        case .ready(let n, _): L("Apply to \(n) apps")
        case .nothingChecked: L("Apply")
        case .needsAppManagement: L("Allow Hue to change apps…")
        }
    }

    /// Short reason shown next to the button and as its tooltip.
    public var hint: String {
        switch self {
        case .ready(_, let pw):
            pw == 0 ? L("Writes the new icons. You can undo it.") : L("macOS asks for your password for \(pw) of them.")
        case .nothingChecked: L("Pick a theme or check some apps first.")
        case .needsAppManagement(let n):
            L("macOS blocks \(n) apps. Click to open System Settings and turn Hue on.")
        }
    }
}
