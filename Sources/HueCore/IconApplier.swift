import Foundation
import AppKit

public enum HueError: LocalizedError {
    case notWritable(String)
    case setIconFailed(String)
    case notRecorded(String)
    case admin(String)

    public var errorDescription: String? {
        switch self {
        case .notWritable(let why): why
        case .setIconFailed(let path):
            L("macOS refused to change the icon of \((path as NSString).lastPathComponent). Allow Hue in System Settings › Privacy & Security › App Management.")
        case .notRecorded(let path): L("Hue has no record of changing \(path).")
        case .admin(let why): why
        }
    }
}

/// Runs privileged icon operations; returns failure messages keyed by path. Injectable for tests.
public typealias AdminPerformer = ([AdminIconWriter.Operation]) throws -> [String: String]

/// Applies and restores Finder custom icons on app bundles.
public enum IconApplier {
    /// Finder stores a folder's custom icon in a file named "Icon\r" inside it.
    public static func hasCustomIcon(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path + "/Icon\r")
    }

    /// The icon to restyle: the cached pre-Hue original when Hue changed this app, else the current icon.
    public static func sourceIcon(for path: String, store: IconStore, size: Int = 1024) -> CGImage {
        if SampleIcons.isImagePath(path), let img = SampleIcons.iconSource(from: URL(fileURLWithPath: path), size: size) {
            return img  // A demo app (an icon image file), used for screenshots and huectl previews.
        }
        if let rec = store.records[path], hasCustomIcon(path), let img = readPNG(at: store.originalURL(for: rec)) {
            return img
        }
        return NSWorkspace.shared.icon(forFile: path).squareCGImage(size: size)
    }

    /// The default admin performer: the system administrator prompt via the bundled helper.
    /// Call it from the main thread.
    public static let systemAdmin: AdminPerformer = { ops in
        // With the optional privileged helper installed (signed builds only), skip the password prompt.
        if PrivilegedHelper.state == .installed { return try PrivilegedHelper.perform(ops) }
        return try MainActor.assumeIsolated { try AdminIconWriter.perform(ops) }
    }

    // MARK: Apply

    /// Applies one style to one app. Root-owned apps go through `admin`.
    @discardableResult
    public static func apply(_ settings: IconSettings, to app: AppEntry, store: IconStore, admin: AdminPerformer? = nil) throws -> CGImage? {
        let r = apply([(app, settings)], store: store, admin: admin)
        if let e = r.failures[app.path] { throw e }
        return r.rendered[app.path]
    }

    public struct BatchResult {
        public var rendered: [String: CGImage] = [:]
        public var failures: [String: Error] = [:]
        public var succeeded: Int { rendered.count }
    }

    /// Applies styles to many apps. All root-owned apps share a single administrator prompt.
    public static func apply(_ jobs: [(AppEntry, IconSettings)], store: IconStore, admin: AdminPerformer?) -> BatchResult {
        var result = BatchResult()
        var restores: [String] = []
        var adminOps: [AdminIconWriter.Operation] = []
        var pending: [String: (AppliedRecord, CGImage)] = [:]
        let fm = FileManager.default

        for (app, settings) in jobs {
            let path = app.path
            let access = AppScanner.access(for: app.url)
            if access == .system { result.failures[path] = HueError.notWritable(access.explanation); continue }
            if settings.style == .original {
                if store.records[path] != nil { restores.append(path) }
                continue
            }
            do {
                var record = store.records[path]
                if record == nil || !hasCustomIcon(path) {
                    // First change, or an update dropped our icon: capture the current icon as the original.
                    let original = NSWorkspace.shared.icon(forFile: path).squareCGImage(size: 1024)
                    let name = IconStore.fileName(for: path)
                    try writePNG(original, to: store.originalsDir.appendingPathComponent(name))
                    let modDate = (try? fm.attributesOfItem(atPath: path)[.modificationDate]) as? Date
                    record = AppliedRecord(path: path, bundleID: app.bundleID, settings: settings, appliedAt: Date(),
                                           originalPNG: name,
                                           hadCustomIcon: record?.hadCustomIcon ?? hasCustomIcon(path),
                                           originalModificationDate: record?.originalModificationDate ?? modDate)
                }
                guard var rec = record, let source = readPNG(at: store.originalURL(for: rec)) else {
                    throw HueError.setIconFailed(path)
                }
                let rendered = IconRenderer.render(source, settings: settings, size: 1024)
                rec.settings = settings
                rec.appliedAt = Date()
                if access.needsAdmin {
                    adminOps.append(.set(path: path, image: rendered))
                    pending[path] = (rec, rendered)
                } else {
                    guard NSWorkspace.shared.setIcon(iconImage(rendered), forFile: path, options: []) else {
                        throw HueError.setIconFailed(path)
                    }
                    store.records[path] = rec
                    result.rendered[path] = rendered
                    refresh(path)
                }
            } catch {
                result.failures[path] = error
            }
        }

        if !pending.isEmpty {
            do {
                guard let admin else { throw HueError.notWritable(AppAccess.locked(owner: "root").explanation) }
                let failed = try admin(adminOps)
                for (path, (rec, img)) in pending {
                    if let why = failed[path] { result.failures[path] = HueError.admin(why); continue }
                    store.records[path] = rec
                    result.rendered[path] = img
                    NSWorkspace.shared.noteFileSystemChanged(path)
                }
            } catch {
                for path in pending.keys { result.failures[path] = error }
            }
        }
        try? store.save()
        if !restores.isEmpty {
            for (p, e) in restore(restores, store: store, admin: admin) { result.failures[p] = e }
        }
        return result
    }

    // MARK: Restore

    public static func restore(_ path: String, store: IconStore, admin: AdminPerformer? = nil) throws {
        guard store.records[path] != nil else { throw HueError.notRecorded(path) }
        if let e = restore([path], store: store, admin: admin)[path] { throw e }
    }

    /// Restores many icons; root-owned apps share one administrator prompt. Returns failures keyed by path.
    @discardableResult
    public static func restore(_ paths: [String], store: IconStore, admin: AdminPerformer?) -> [String: Error] {
        var failures: [String: Error] = [:]
        var adminOps: [AdminIconWriter.Operation] = []
        let fm = FileManager.default
        func forget(_ rec: AppliedRecord) {
            try? fm.removeItem(at: store.originalURL(for: rec))
            store.records[rec.path] = nil
        }
        for path in paths {
            guard let rec = store.records[path] else { failures[path] = HueError.notRecorded(path); continue }
            guard fm.fileExists(atPath: path) else { forget(rec); continue }  // The app was deleted.
            let original = rec.hadCustomIcon ? readPNG(at: store.originalURL(for: rec)) : nil
            if AppScanner.access(for: URL(fileURLWithPath: path)).needsAdmin {
                if let original { adminOps.append(.set(path: path, image: original)) }
                else { adminOps.append(.remove(path: path, modificationDate: rec.originalModificationDate)) }
                continue
            }
            guard NSWorkspace.shared.setIcon(original.map(iconImage), forFile: path, options: []) else {
                failures[path] = HueError.setIconFailed(path); continue
            }
            if !rec.hadCustomIcon { removeEmptyFinderInfo(path) }
            if let d = rec.originalModificationDate {
                try? fm.setAttributes([.modificationDate: d], ofItemAtPath: path)
            }
            NSWorkspace.shared.noteFileSystemChanged(path)
            forget(rec)
        }
        if !adminOps.isEmpty {
            do {
                guard let admin else { throw HueError.notWritable(AppAccess.locked(owner: "root").explanation) }
                let failed = try admin(adminOps)
                for op in adminOps {
                    if let why = failed[op.path] { failures[op.path] = HueError.admin(why); continue }
                    if let rec = store.records[op.path] { forget(rec) }
                    NSWorkspace.shared.noteFileSystemChanged(op.path)
                }
            } catch {
                for op in adminOps { failures[op.path] = error }
            }
        }
        try? store.save()
        return failures
    }

    /// Restores every recorded icon. Returns failures keyed by path.
    public static func restoreAll(store: IconStore, admin: AdminPerformer? = nil) -> [String: Error] {
        restore(store.records.keys.sorted(), store: store, admin: admin)
    }

    // MARK: Re-apply

    /// Re-applies recorded icons (e.g. after app updates replaced the bundles).
    /// `onlyLost` limits it to apps whose custom icon disappeared; `includeAdmin: false` skips root-owned apps.
    public static func reapplyAll(store: IconStore, admin: AdminPerformer? = nil, onlyLost: Bool = false,
                                  includeAdmin: Bool = true) -> BatchResult {
        let paths = onlyLost ? needsReapply(store: store) : store.records.keys.sorted()
        let jobs: [(AppEntry, IconSettings)] = paths.compactMap { path in
            guard let rec = store.records[path], let app = AppScanner.entry(for: URL(fileURLWithPath: path)) else { return nil }
            if !includeAdmin && app.access.needsAdmin { return nil }
            return (app, rec.settings)
        }
        return apply(jobs, store: store, admin: admin)
    }

    /// Apps whose recorded custom icon is gone (usually because an update replaced the bundle).
    public static func needsReapply(store: IconStore) -> [String] {
        ReapplyPlanner.lost(records: Array(store.records.keys),
                            exists: { FileManager.default.fileExists(atPath: $0) },
                            hasIcon: hasCustomIcon)
    }

    // MARK: Helpers

    /// Pixel sizes of the representations handed to `NSWorkspace.setIcon`, which become the icns entries.
    public static let iconPixelSizes = [16, 32, 64, 128, 256, 512, 1024]

    /// An NSImage with one PNG-backed, alpha-carrying representation per icon size. Translucent styles
    /// depend on the alpha surviving into the icns, and downscaling each size here (rather than leaving it
    /// to the icns encoder) keeps small sizes crisp.
    public static func iconImage(_ image: CGImage) -> NSImage {
        let icon = NSImage(size: NSSize(width: 512, height: 512))
        for px in iconPixelSizes {
            let scaled = px == image.width ? image : Bitmap(cgImage: image, width: px, height: px).makeCGImage()
            guard let png = NSBitmapImageRep(cgImage: scaled).representation(using: .png, properties: [:]),
                  let rep = NSBitmapImageRep(data: png) else { continue }
            rep.size = NSSize(width: px, height: px)
            icon.addRepresentation(rep)
        }
        return icon
    }

    /// Nudges Finder / Dock / LaunchServices to pick up a changed icon.
    public static func refresh(_ path: String) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path)
        NSWorkspace.shared.noteFileSystemChanged(path)
    }

    /// The Dock caches icons aggressively; restarting it is the reliable way to refresh.
    public static func restartDock() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
        p.waitUntilExit()
    }

    /// setIcon(nil) can leave an all-zero com.apple.FinderInfo attribute behind; drop it to leave no trace.
    static func removeEmptyFinderInfo(_ path: String) {
        let name = "com.apple.FinderInfo"
        let len = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard len > 0 else { return }
        var buf = [UInt8](repeating: 0, count: len)
        guard getxattr(path, name, &buf, len, 0, XATTR_NOFOLLOW) == len else { return }
        if buf.allSatisfy({ $0 == 0 }) { removexattr(path, name, XATTR_NOFOLLOW) }
    }
}
