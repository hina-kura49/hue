import Foundation
import AppKit

public enum AppAccess: Hashable, Sendable {
    /// The user can change this icon.
    case writable
    /// System app on the sealed / SIP-protected volume. Never touched.
    case system
    /// Not writable by the current user (typically root-owned App Store or installer apps).
    /// Hue changes these through the macOS administrator prompt.
    case locked(owner: String)
    /// Owned by the user, but macOS App Management protection blocks writes from this process.
    case protected

    public var label: String {
        switch self {
        case .writable: "Writable"
        case .system: "System app (SIP-protected)"
        case .locked(let owner): "Owned by \(owner) (admin)"
        case .protected: "Protected by App Management"
        }
    }

    /// Hue can change the icon (possibly after an administrator prompt or the App Management permission).
    public var isChangeable: Bool { self != .system }

    /// Needs the administrator prompt.
    public var needsAdmin: Bool {
        if case .locked = self { return true }
        return false
    }

    public var explanation: String {
        switch self {
        case .writable:
            L("Hue can change this icon.")
        case .system:
            L("Lives on the read-only system volume. macOS does not allow changing it.")
        case .locked(let owner):
            L("This app is owned by \(owner). macOS will ask for an administrator password when you apply; you type it into the system dialog, Hue never sees it.")
        case .protected:
            L("You own this app, but macOS App Management protection blocks changes to it. Allow Hue in System Settings › Privacy & Security › App Management.")
        }
    }
}

public struct AppEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String?
    public let access: AppAccess
    public let isAppStore: Bool

    public var url: URL { URL(fileURLWithPath: path) }

    public init(path: String, name: String, bundleID: String?, access: AppAccess, isAppStore: Bool) {
        self.path = path; self.name = name; self.bundleID = bundleID; self.access = access; self.isAppStore = isAppStore
    }
}

public enum AppScanner {
    public static var defaultRoots: [URL] {
        [URL(fileURLWithPath: "/Applications"),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    public static let systemRoot = URL(fileURLWithPath: "/System/Applications")

    /// Lists .app bundles in the roots (and one level of subfolders, e.g. /Applications/Utilities).
    public static func scan(roots: [URL] = defaultRoots, includeSystem: Bool = false) -> [AppEntry] {
        var found: [String: AppEntry] = [:]
        let fm = FileManager.default
        let allRoots = roots + (includeSystem ? [systemRoot, systemRoot.appendingPathComponent("Utilities")] : [])
        for root in allRoots {
            guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            for item in items where !item.lastPathComponent.hasPrefix(".") {
                if item.pathExtension == "app" {
                    if let e = entry(for: item) { found[e.path] = e }
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let sub = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    for s in sub where s.pathExtension == "app" {
                        if let e = entry(for: s) { found[e.path] = e }
                    }
                }
            }
        }
        return found.values
            .filter { includeSystem || $0.access != .system }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func entry(for url: URL) -> AppEntry? {
        let path = url.path
        let resolved = url.resolvingSymlinksInPath().path
        let bundle = Bundle(url: url)
        let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        let isAppStore = FileManager.default.fileExists(atPath: resolved + "/Contents/_MASReceipt/receipt")
        return AppEntry(path: path, name: name, bundleID: bundle?.bundleIdentifier,
                        access: access(for: url), isAppStore: isAppStore)
    }

    public static func access(for url: URL) -> AppAccess {
        let resolved = url.resolvingSymlinksInPath().path
        if resolved.hasPrefix("/System/") || resolved.hasPrefix("/usr/") { return .system }
        let fm = FileManager.default
        if fm.isWritableFile(atPath: resolved) { return .writable }
        let owner = (try? fm.attributesOfItem(atPath: resolved)[.ownerAccountName] as? String) ?? "another user"
        return owner == NSUserName() ? .protected : .locked(owner: owner)
    }
}
