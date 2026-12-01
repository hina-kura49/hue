import Foundation
import AppKit

/// Detects macOS App Management protection (System Settings › Privacy & Security › App Management).
///
/// When it is off for Hue, macOS refuses writes to many apps even though the user owns them. The reliable
/// test is a harmless write: set and immediately remove a private extended attribute on the bundle. A refused
/// write fails with EPERM and changes nothing; it also makes macOS list Hue in that settings pane, so the user
/// only has to flip the switch.
public enum AppManagement {
    public enum Status: Equatable, Sendable {
        /// Hue may modify apps.
        case allowed
        /// macOS blocked the test write.
        case denied
        /// No user-owned app to test against (nothing to do).
        case unknown
    }

    static let probeAttribute = "io.github.hina-kura49.hue.probe"

    /// The App Management pane in System Settings.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!

    public static func openSettings() {
        NSWorkspace.shared.open(settingsURL)
    }

    /// Attempts the harmless test write on one bundle.
    public static func probe(_ path: String) -> Status {
        let value: [UInt8] = [0x31]
        if setxattr(path, probeAttribute, value, value.count, 0, XATTR_NOFOLLOW) == 0 {
            removexattr(path, probeAttribute, XATTR_NOFOLLOW)
            return .allowed
        }
        return errno == EPERM || errno == EACCES ? .denied : .unknown
    }

    /// Probes the first user-owned app that the quick access check reports as blocked.
    /// Root-owned apps are skipped: they fail for ownership reasons, not App Management.
    public static func status(of apps: [AppEntry]) -> Status {
        let me = NSUserName()
        let candidates = apps.filter { $0.access == .protected } + apps.filter { $0.access == .writable }
        for app in candidates {
            let owner = (try? FileManager.default.attributesOfItem(atPath: app.path)[.ownerAccountName] as? String) ?? ""
            guard owner == me else { continue }
            let s = probe(app.path)
            if s != .unknown { return s }
        }
        return .unknown
    }
}
