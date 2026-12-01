import Foundation

/// One icon Hue has changed, persisted so it can be restored or re-applied later.
public struct AppliedRecord: Codable, Hashable, Sendable {
    public var path: String
    public var bundleID: String?
    public var settings: IconSettings
    public var appliedAt: Date
    /// File name (in the originals folder) of the icon the app had before Hue touched it.
    public var originalPNG: String
    /// True when the app already had a Finder custom icon; restore puts that image back.
    public var hadCustomIcon: Bool
    /// Bundle modification date before the first change, restored on undo.
    public var originalModificationDate: Date?
}

/// JSON record of applied icons in ~/Library/Application Support/Hue (or a custom directory for tests).
public final class IconStore {
    public let directory: URL
    public var records: [String: AppliedRecord] = [:]

    public var fileURL: URL { directory.appendingPathComponent("applied.json") }
    public var originalsDir: URL { directory.appendingPathComponent("originals", isDirectory: true) }

    public static var defaultDirectory: URL {
        // HUE_SUPPORT_DIR keeps demos and screenshots away from the user's real data.
        if let d = ProcessInfo.processInfo.environment["HUE_SUPPORT_DIR"], !d.isEmpty { return URL(fileURLWithPath: d, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hue", isDirectory: true)
    }

    public init(directory: URL = IconStore.defaultDirectory) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: originalsDir, withIntermediateDirectories: true)
        load()
    }

    public func load() {
        guard let data = try? Data(contentsOf: fileURL) else { records = [:]; return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        records = (try? dec.decode([String: AppliedRecord].self, from: data)) ?? [:]
    }

    public func save() throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        try enc.encode(records).write(to: fileURL, options: .atomic)
    }

    public func originalURL(for record: AppliedRecord) -> URL { originalsDir.appendingPathComponent(record.originalPNG) }

    static func fileName(for path: String) -> String {
        // Stable, filesystem-safe name derived from the bundle path.
        var h: UInt64 = 0xcbf29ce484222325
        for b in path.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(format: "%016llx.png", h)
    }
}
