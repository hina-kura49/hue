import Foundation

/// How the Home Screen treats the macOS Dock.
public struct DockSettings: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Leave the Dock alone.
        case keep
        /// Hide the Dock until the pointer reaches the screen edge.
        case autoHide
        /// Only the favorites the user picks (plus running apps), optionally smaller or only running apps.
        case minimal

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .keep: L("Keep as is")
            case .autoHide: L("Hide automatically")
            case .minimal: L("Minimal")
            }
        }
    }

    public var mode: Mode
    /// Minimal mode: the apps kept in the Dock, in order. `HomeIconGroup.spacer` adds a spacer tile.
    public var favorites: [String]
    /// Minimal mode: show only running apps (Dock's `static-only`).
    public var staticOnly: Bool
    /// Minimal mode: icon size in points (Dock's `tilesize`, 16...128), or nil to keep the current size.
    public var tileSize: Int?
    /// Minimal mode: also hide the Dock automatically.
    public var autoHide: Bool

    public init(mode: Mode = .keep, favorites: [String] = [], staticOnly: Bool = false, tileSize: Int? = nil, autoHide: Bool = false) {
        self.mode = mode; self.favorites = favorites; self.staticOnly = staticOnly; self.tileSize = tileSize; self.autoHide = autoHide
    }
}

/// Changes the Dock through its preferences (`com.apple.dock`) and puts it back exactly.
///
/// Before the first change the whole domain is exported to `dock-backup.plist`; Restore imports that file again,
/// so every Dock setting (apps, folders, size, position…) returns as it was. Changes are applied with
/// `defaults` and take effect when the Dock restarts (`killall Dock`). Nothing here can change the Dock bar's
/// own look: its background is drawn by macOS.
public struct DockConfigurator {
    public static let domain = "com.apple.dock"
    public let backupURL: URL
    /// Where the new settings are written before `defaults import`.
    public let stagingURL: URL

    public init(directory: URL) {
        backupURL = directory.appendingPathComponent("dock-backup.plist")
        stagingURL = directory.appendingPathComponent("dock-staged.plist")
    }

    public var hasBackup: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    // MARK: Plist generation (pure)

    /// The Dock tile for an app bundle (the format the Dock writes itself).
    public static func tile(for app: String, bundleID: String?, label: String) -> [String: Any] {
        if app == HomeIconGroup.spacer {
            return ["tile-data": [String: Any](), "tile-type": "spacer-tile"]
        }
        var url = URL(fileURLWithPath: app, isDirectory: true).absoluteString
        if !url.hasSuffix("/") { url += "/" }
        var data: [String: Any] = [
            "file-data": ["_CFURLString": url, "_CFURLStringType": 15] as [String: Any],
            "file-label": label,
            "file-type": 41,
        ]
        if let bundleID { data["bundle-identifier"] = bundleID }
        return ["tile-data": data, "tile-type": "file-tile"]
    }

    /// The Dock's settings after applying `settings` to `current` (the exported domain). Keys Hue doesn't
    /// manage are kept as they are.
    public static func configuredDomain(_ current: [String: Any], settings: DockSettings,
                                        bundleID: (String) -> String? = { Bundle(path: $0)?.bundleIdentifier },
                                        label: (String) -> String = HomeScreenRenderer.appName) -> [String: Any] {
        var d = current
        switch settings.mode {
        case .keep:
            break
        case .autoHide:
            d["autohide"] = true
        case .minimal:
            d["persistent-apps"] = settings.favorites.map { tile(for: $0, bundleID: $0 == HomeIconGroup.spacer ? nil : bundleID($0), label: label($0)) }
            d["static-only"] = settings.staticOnly
            if let size = settings.tileSize { d["tilesize"] = min(128, max(16, size)) }
            if settings.autoHide { d["autohide"] = true }
            d["show-recents"] = false
        }
        return d
    }

    public static func plistData(_ dict: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    public static func dictionary(_ data: Data) -> [String: Any]? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    // MARK: Commands

    public var exportCommand: SystemCommand { .defaults("export", Self.domain, backupURL.path) }
    /// Reads the current domain as a plist on standard output.
    public static var readCommand: SystemCommand { .defaults("export", domain, "-") }

    /// The exact commands `apply` runs, in order (a dry run). Empty for `.keep`.
    public func plan(_ settings: DockSettings) -> [SystemCommand] {
        guard settings.mode != .keep else { return [] }
        var cmds: [SystemCommand] = []
        if !hasBackup { cmds.append(exportCommand) }
        switch settings.mode {
        case .keep: break
        case .autoHide: cmds.append(.defaults("write", Self.domain, "autohide", "-bool", "true"))
        case .minimal: cmds.append(.defaults("import", Self.domain, stagingURL.path))
        }
        cmds.append(.killall("Dock"))
        return cmds
    }

    public var restoreCommands: [SystemCommand] {
        [.defaults("import", Self.domain, backupURL.path), .killall("Dock")]
    }

    /// Backs up the Dock (once), then applies `settings`.
    public func apply(_ settings: DockSettings, runner: SystemCommandRunner) throws {
        guard settings.mode != .keep else { return }
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if settings.mode == .minimal {
            let current = Self.dictionary(try runner.check(Self.readCommand)) ?? [:]
            try Self.plistData(Self.configuredDomain(current, settings: settings)).write(to: stagingURL, options: .atomic)
        }
        for c in plan(settings) {
            if c.executable.hasSuffix("killall") { _ = try runner.run(c) } else { _ = try runner.check(c) }
        }
    }

    /// Puts the backed-up Dock back and removes the backup.
    public func restore(runner: SystemCommandRunner) throws {
        guard hasBackup else { return }
        _ = try runner.check(restoreCommands[0])
        _ = try runner.run(restoreCommands[1])
        try? FileManager.default.removeItem(at: backupURL)
        try? FileManager.default.removeItem(at: stagingURL)
    }
}
