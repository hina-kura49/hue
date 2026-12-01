import Foundation

/// The desktop picture a display had before the Home Screen replaced it, with its options, so Restore can put
/// it back as it was.
public struct WallpaperOriginal: Codable, Hashable, Sendable {
    public var url: String
    /// NSImageScaling raw value.
    public var scaling: Int?
    public var allowClipping: Bool?
    public var fillColor: RGBA?
    public init(url: String, scaling: Int? = nil, allowClipping: Bool? = nil, fillColor: RGBA? = nil) {
        self.url = url; self.scaling = scaling; self.allowClipping = allowClipping; self.fillColor = fillColor
    }
}

/// What is currently applied, and what to restore.
public struct HomeScreenState: Codable, Hashable, Sendable {
    public var active = false
    /// Display key → the picture it had before the first Apply. Kept across re-applies until Restore.
    public var originals: [String: WallpaperOriginal] = [:]
    /// Display key → the picture Hue rendered for it.
    public var rendered: [String: String] = [:]
    /// Finder's CreateDesktop before Hue hid the desktop files (nil: Hue didn't change it).
    public var desktopFiles: DesktopFiles.Previous?
    /// True while the Dock is changed (its backup is dock-backup.plist).
    public var dockChanged = false
    public init() {}
}

/// Files of the Home Screen in ~/Library/Application Support/Hue/HomeScreen/.
public final class HomeScreenStore {
    public let directory: URL
    public var layoutURL: URL { directory.appendingPathComponent("layout.json") }
    public var stateURL: URL { directory.appendingPathComponent("state.json") }
    public var picturesDir: URL { directory.appendingPathComponent("pictures", isDirectory: true) }
    public var dock: DockConfigurator { DockConfigurator(directory: directory) }

    public static var defaultDirectory: URL { IconStore.defaultDirectory.appendingPathComponent("HomeScreen", isDirectory: true) }

    public init(directory: URL = HomeScreenStore.defaultDirectory) {
        self.directory = directory
    }

    private func ensure() throws {
        try FileManager.default.createDirectory(at: picturesDir, withIntermediateDirectories: true)
    }

    public func loadLayout() -> HomeScreenLayout? {
        (try? Data(contentsOf: layoutURL)).flatMap { try? HomeScreenLayout.decode($0) }
    }

    public func saveLayout(_ layout: HomeScreenLayout) throws {
        try ensure()
        try layout.encoded().write(to: layoutURL, options: .atomic)
    }

    public func loadState() -> HomeScreenState {
        (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(HomeScreenState.self, from: $0) } ?? HomeScreenState()
    }

    public func saveState(_ state: HomeScreenState) throws {
        try ensure()
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(state).write(to: stateURL, options: .atomic)
    }

    /// A new file name for a display's picture. macOS caches desktop pictures by path, so each Apply gets its own.
    public func newPictureURL(display: String, date: Date = Date()) throws -> URL {
        try ensure()
        let safe = display.replacingOccurrences(of: "/", with: "-")
        return picturesDir.appendingPathComponent("home-\(safe)-\(Int(date.timeIntervalSince1970 * 1000)).png")
    }

    /// Deletes rendered pictures that are no longer in use.
    public func removePictures(except keep: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: picturesDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where !keep.contains(f.path) { try? FileManager.default.removeItem(at: f) }
    }
}
