import Foundation

/// Where Hue.app was opened from, and the one-button "Move to Applications" of the first-run guide.
///
/// People often open an app straight from the disk image or from Downloads. It then stops working when the disk
/// image is ejected, and macOS may run it from a read-only random folder (App Translocation). The guide offers to
/// copy Hue into Applications and reopen it from there.
///
/// Safety rules: an existing app with the same name is never replaced, the copy you opened is left where it is,
/// and a half-finished copy never appears under the final name (Hue copies to a temporary name and renames).
public enum InstallLocation {
    public enum Place: Equatable, Sendable {
        /// In /Applications or ~/Applications (or a folder inside them).
        case applications
        /// On a mounted volume such as the disk image (/Volumes/…).
        case diskImage
        /// macOS runs the app from a read-only random folder because it was opened in place after downloading.
        case translocated
        /// Anywhere else, e.g. Downloads or the Desktop.
        case elsewhere

        public var isInApplications: Bool { self == .applications }
    }

    public enum CopyResult: Equatable, Sendable {
        /// Hue is now at this URL.
        case copied(URL)
        /// An app with this name is already there; nothing was changed.
        case alreadyThere(URL)
    }

    /// Where `bundle` lives. `home` is the user's home folder (a parameter so tests can use a temporary one).
    public static func place(of bundle: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Place {
        let path = bundle.standardizedFileURL.path
        if path.contains("/AppTranslocation/") { return .translocated }
        let homeApps = home.standardizedFileURL.appendingPathComponent("Applications").path
        for root in ["/Applications", "/System/Applications", homeApps] where path.hasPrefix(root + "/") {
            return .applications
        }
        if path.hasPrefix("/Volumes/") { return .diskImage }
        return .elsewhere
    }

    /// The folders Hue tries, in order: /Applications, then ~/Applications (for accounts that can't write
    /// /Applications).
    public static func defaultDestinations(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true), home.appendingPathComponent("Applications", isDirectory: true)]
    }

    /// Copies `bundle` into the first destination folder that accepts it.
    ///
    /// If an app with the same name is already in a destination, nothing is written and `.alreadyThere` is
    /// returned for it. Only the last folder in the list is created when it is missing (~/Applications).
    public static func copy(_ bundle: URL, to destinations: [URL] = defaultDestinations()) throws -> CopyResult {
        let fm = FileManager.default
        let name = bundle.lastPathComponent
        for folder in destinations {
            let target = folder.appendingPathComponent(name)
            if fm.fileExists(atPath: target.path) { return .alreadyThere(target) }
        }
        var lastError: Error = CocoaError(.fileWriteNoPermission)
        for (i, folder) in destinations.enumerated() {
            if !fm.fileExists(atPath: folder.path) {
                guard i == destinations.count - 1 else { continue }
                do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch { lastError = error; continue }
            }
            guard fm.isWritableFile(atPath: folder.path) else { continue }
            let target = folder.appendingPathComponent(name)
            let partial = folder.appendingPathComponent(".\(name).hue-partial-\(ProcessInfo.processInfo.processIdentifier)")
            do {
                try? fm.removeItem(at: partial)
                try fm.copyItem(at: bundle, to: partial)
                // Someone may have put an app there while we copied: never replace it.
                if fm.fileExists(atPath: target.path) {
                    try? fm.removeItem(at: partial)
                    return .alreadyThere(target)
                }
                try fm.moveItem(at: partial, to: target)
                return .copied(target)
            } catch {
                try? fm.removeItem(at: partial)
                lastError = error
            }
        }
        throw lastError
    }
}
