import Foundation
import CoreServices

/// Pure decisions for the auto re-apply watcher (kept separate so they are unit-testable).
public enum ReapplyPlanner {
    /// Maps raw FSEvents paths to the .app bundles they belong to, limited to bundles that sit directly in
    /// (or one folder below) one of `roots`.
    public static func bundles(forEventPaths paths: [String], roots: [String]) -> Set<String> {
        var out = Set<String>()
        for raw in paths {
            let path = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
            for root in roots {
                let r = root.hasSuffix("/") ? String(root.dropLast()) : root
                guard path.hasPrefix(r + "/") else { continue }
                let comps = path.dropFirst(r.count + 1).split(separator: "/", omittingEmptySubsequences: true)
                if let i = comps.prefix(2).firstIndex(where: { $0.hasSuffix(".app") }) {
                    out.insert(r + "/" + comps[...i].joined(separator: "/"))
                }
            }
        }
        return out
    }

    /// Recorded apps that still exist but lost their custom icon.
    public static func lost(records: [String], exists: (String) -> Bool, hasIcon: (String) -> Bool) -> [String] {
        records.filter { exists($0) && !hasIcon($0) }.sorted()
    }

    /// Which recorded apps to look at after an event batch: the touched bundles that Hue has a record for.
    public static func affected(eventPaths: [String], roots: [String], records: Set<String>) -> [String] {
        bundles(forEventPaths: eventPaths, roots: roots).intersection(records).sorted()
    }
}

/// Watches folders with FSEvents and reports changed paths, coalesced over `latency` seconds.
public final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let handler: ([String]) -> Void

    public init(paths: [String], latency: TimeInterval = 3, handler: @escaping ([String]) -> Void) {
        self.handler = handler
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, rawPaths, _, _ in
            guard let info else { return }
            let me = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let cfPaths = unsafeBitCast(rawPaths, to: NSArray.self)
            let list = (0..<count).compactMap { cfPaths[$0] as? String }
            me.handler(list)
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        stream = FSEventStreamCreate(nil, callback, &ctx, paths as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit { stop() }
}

/// The login item that starts Hue's lightweight background watcher (`Hue --background`).
///
/// Implemented as a per-user LaunchAgent in ~/Library/LaunchAgents because it works for an unsigned app
/// (SMAppService.agent needs a signed bundle) and lets us pass the `--background` argument.
public enum LoginItem {
    public static let label = "io.github.hina-kura49.hue.watcher"

    public static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    public static func plist(executable: String) -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [executable, "--background"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
    }

    public static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    /// The executable the installed agent points at, if any.
    public static var installedExecutable: String? {
        guard let d = NSDictionary(contentsOf: plistURL), let args = d["ProgramArguments"] as? [String] else { return nil }
        return args.first
    }

    /// Writes the agent and starts it now.
    public static func enable(executable: String) throws {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist(executable: executable), format: .xml, options: 0)
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
        try data.write(to: plistURL, options: .atomic)
        launchctl(["bootstrap", "gui/\(getuid())", plistURL.path])
    }

    /// Stops the agent and removes it.
    public static func disable() {
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
        try? FileManager.default.removeItem(at: plistURL)
    }

    @discardableResult
    static func launchctl(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
