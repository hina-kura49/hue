import Foundation
import Darwin

/// Low-level Finder custom icon operations on a folder (an .app bundle is a folder).
///
/// A folder's custom icon is an invisible file named "Icon\r" inside it whose resource fork holds an
/// 'icns' resource, plus the kHasCustomIcon bit in the folder's com.apple.FinderInfo.
///
/// This module is Foundation-only on purpose: the privileged helper links nothing else, and it can only
/// install or remove that one file and flag.
public enum CustomIconFS {
    public static let iconFileName = "Icon\r"
    static let finderInfo = "com.apple.FinderInfo"
    static let resourceFork = "com.apple.ResourceFork"
    /// Upper bound for an icon resource fork; real ones are a few MB.
    public static let maxForkSize = 64 * 1024 * 1024

    public enum FSError: Error, CustomStringConvertible, Equatable {
        case invalidTarget(String)
        case invalidSource(String)
        case io(String, Int32)

        public var description: String {
            switch self {
            case .invalidTarget(let why): "invalid target: \(why)"
            case .invalidSource(let why): "invalid icon source: \(why)"
            case .io(let what, let code): "\(what) failed: \(String(cString: strerror(code)))"
            }
        }
    }

    // MARK: Validation

    /// Accepts only a real (non-symlink) directory named *.app that sits directly in, or one folder below,
    /// one of `roots`, and never anything on the system volume.
    public static func validateTarget(_ path: String, roots: [String]) throws {
        let comps = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), !comps.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw FSError.invalidTarget("path must be absolute and normalized")
        }
        guard path.hasSuffix(".app"), !path.contains("\r"), !path.contains("\n") else {
            throw FSError.invalidTarget("not an .app path")
        }
        guard !path.hasPrefix("/System/"), !path.hasPrefix("/usr/"), !path.hasPrefix("/Library/") else {
            throw FSError.invalidTarget("system location")
        }
        let parent = (path as NSString).deletingLastPathComponent
        let grand = (parent as NSString).deletingLastPathComponent
        guard roots.contains(where: { $0 == parent || ($0 == grand && !parent.hasSuffix(".app")) }) else {
            throw FSError.invalidTarget("not inside an applications folder")
        }
        var st = stat()
        guard lstat(path, &st) == 0 else { throw FSError.invalidTarget("does not exist") }
        guard (st.st_mode & S_IFMT) == S_IFDIR else { throw FSError.invalidTarget("not a directory (symlinks are refused)") }
        // Every ancestor must be a real directory too, so a symlinked folder cannot redirect the write.
        var ancestor = parent
        while ancestor != "/" && !ancestor.isEmpty {
            guard lstat(ancestor, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
                throw FSError.invalidTarget("ancestor \(ancestor) is not a real directory")
            }
            ancestor = (ancestor as NSString).deletingLastPathComponent
        }
    }

    // MARK: Read helpers

    static func getXattr(_ path: String, _ name: String, maxSize: Int = maxForkSize) -> [UInt8]? {
        let len = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard len >= 0, len <= maxSize else { return nil }
        var buf = [UInt8](repeating: 0, count: len)
        if len == 0 { return buf }
        guard getxattr(path, name, &buf, len, 0, XATTR_NOFOLLOW) == len else { return nil }
        return buf
    }

    static func setXattr(_ path: String, _ name: String, _ value: [UInt8]) throws {
        guard setxattr(path, name, value, value.count, 0, XATTR_NOFOLLOW) == 0 else { throw FSError.io("setxattr \(name)", errno) }
    }

    /// True when `fork` looks like a Mac resource fork containing an 'icns' resource.
    public static func isIconResourceFork(_ fork: [UInt8]) -> Bool {
        guard fork.count >= 256 + 30 else { return false }
        func u32(_ o: Int) -> Int { Int(fork[o]) << 24 | Int(fork[o + 1]) << 16 | Int(fork[o + 2]) << 8 | Int(fork[o + 3]) }
        func u16(_ o: Int) -> Int { Int(fork[o]) << 8 | Int(fork[o + 1]) }
        let dataOffset = u32(0), mapOffset = u32(4), dataLength = u32(8), mapLength = u32(12)
        guard dataOffset >= 16, mapOffset >= 16, mapLength >= 30,
              dataOffset + dataLength <= fork.count, mapOffset + mapLength <= fork.count else { return false }
        let typeListOffset = mapOffset + u16(mapOffset + 24)
        guard typeListOffset + 2 <= fork.count else { return false }
        let types = u16(typeListOffset) &+ 1
        for t in 0..<min(types, 64) {
            let o = typeListOffset + 2 + t * 8
            guard o + 4 <= fork.count else { return false }
            if fork[o..<(o + 4)].elementsEqual("icns".utf8) { return true }
        }
        return false
    }

    /// Reads the icon resource fork from the "Icon\r" file prepared inside `folder`. The file must be a regular file
    /// (not a symlink) not owned by root, so a privileged caller cannot be tricked into copying a root-only file.
    public static func readIconFork(fromFolder folder: String) throws -> [UInt8] {
        let source = folder + "/" + iconFileName
        var st = stat()
        guard lstat(source, &st) == 0 else { throw FSError.invalidSource("does not exist") }
        guard (st.st_mode & S_IFMT) == S_IFREG else { throw FSError.invalidSource("not a regular file") }
        guard st.st_uid != 0 else { throw FSError.invalidSource("must be owned by a regular user") }
        guard let fork = getXattr(source, resourceFork), isIconResourceFork(fork) else {
            throw FSError.invalidSource("no icon resource fork")
        }
        return fork
    }

    // MARK: Flags

    /// Returns `info` (32 bytes of FinderInfo, or zeros) with the custom-icon flag set or cleared.
    public static func finderInfo(_ info: [UInt8]?, customIcon: Bool) -> [UInt8] {
        var b = info ?? []
        if b.count != 32 { b = [UInt8](repeating: 0, count: 32) }
        // finderFlags is a big-endian UInt16 at offset 8; kHasCustomIcon = 0x0400.
        if customIcon { b[8] |= 0x04 } else { b[8] &= ~0x04 }
        return b
    }

    public static func hasCustomIcon(_ folder: String) -> Bool {
        let flag = (getXattr(folder, finderInfo, maxSize: 32).map { $0.count == 32 && ($0[8] & 0x04) != 0 }) ?? false
        return flag && FileManager.default.fileExists(atPath: folder + "/" + iconFileName)
    }

    // MARK: Install / remove

    /// Installs `fork` as the folder's custom icon (replacing any existing one) and sets the flag.
    public static func install(fork: [UInt8], into folder: String) throws {
        guard isIconResourceFork(fork) else { throw FSError.invalidSource("no icon resource fork") }
        let icon = folder + "/" + iconFileName
        // Never follow a pre-existing symlink named Icon\r.
        var st = stat()
        if lstat(icon, &st) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFREG else { throw FSError.invalidTarget("existing Icon file is not a regular file") }
        }
        let fd = open(icon, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { throw FSError.io("create Icon file", errno) }
        close(fd)
        try setXattr(icon, resourceFork, fork)
        var invisible = [UInt8](repeating: 0, count: 32)
        invisible[8] = 0x40  // kIsInvisible
        try setXattr(icon, finderInfo, invisible)
        try setXattr(folder, finderInfo, finderInfo(getXattr(folder, finderInfo, maxSize: 32), customIcon: true))
    }

    /// Removes the folder's custom icon and clears the flag. FinderInfo left all-zero is deleted.
    public static func remove(from folder: String) throws {
        let icon = folder + "/" + iconFileName
        var st = stat()
        if lstat(icon, &st) == 0 {
            guard unlink(icon) == 0 else { throw FSError.io("remove Icon file", errno) }
        }
        let info = finderInfo(getXattr(folder, finderInfo, maxSize: 32), customIcon: false)
        if info.allSatisfy({ $0 == 0 }) {
            if removexattr(folder, finderInfo, XATTR_NOFOLLOW) != 0 && errno != ENOATTR {
                throw FSError.io("removexattr FinderInfo", errno)
            }
        } else {
            try setXattr(folder, finderInfo, info)
        }
    }

    /// Sets the folder's modification date (used to nudge Finder/Dock, or restore the original date).
    public static func setModificationDate(_ folder: String, _ date: Date) {
        let t = date.timeIntervalSince1970
        var times = [timeval(tv_sec: Int(t), tv_usec: 0), timeval(tv_sec: Int(t), tv_usec: Int32((t - t.rounded(.down)) * 1e6))]
        _ = lutimes(folder, &times)
    }
}

/// The command language of the privileged helper. Kept tiny and positional so it is easy to audit:
///
///     hue-helper set-icon <app path> <folder holding a prepared Icon\r file>
///     hue-helper remove-icon <app path> <modification date as Unix seconds, or 0 to touch>
///
/// Commands can be repeated in one invocation so a batch needs only one password prompt.
public enum HelperCommand: Equatable {
    case setIcon(app: String, source: String)
    case removeIcon(app: String, modificationDate: Double)

    public var app: String {
        switch self {
        case .setIcon(let a, _), .removeIcon(let a, _): a
        }
    }

    public var arguments: [String] {
        switch self {
        case .setIcon(let a, let s): ["set-icon", a, s]
        case .removeIcon(let a, let d): ["remove-icon", a, String(format: "%.0f", d)]
        }
    }

    public static func parse(_ args: [String]) throws -> [HelperCommand] {
        var out: [HelperCommand] = []
        var i = 0
        while i < args.count {
            guard i + 2 < args.count else { throw CustomIconFS.FSError.invalidTarget("incomplete command") }
            switch args[i] {
            case "set-icon": out.append(.setIcon(app: args[i + 1], source: args[i + 2]))
            case "remove-icon":
                guard let d = Double(args[i + 2]), d >= 0 else { throw CustomIconFS.FSError.invalidTarget("bad date") }
                out.append(.removeIcon(app: args[i + 1], modificationDate: d))
            default: throw CustomIconFS.FSError.invalidTarget("unknown command \(args[i])")
            }
            i += 3
        }
        guard !out.isEmpty, out.count <= 500 else { throw CustomIconFS.FSError.invalidTarget("no commands") }
        return out
    }

    /// Validates and runs one command. Returns nil on success or an error message.
    public static func run(_ cmd: HelperCommand, roots: [String]) -> String? {
        do {
            try CustomIconFS.validateTarget(cmd.app, roots: roots)
            switch cmd {
            case .setIcon(let app, let source):
                let fork = try CustomIconFS.readIconFork(fromFolder: source)
                try CustomIconFS.install(fork: fork, into: app)
                CustomIconFS.setModificationDate(app, Date())
            case .removeIcon(let app, let d):
                try CustomIconFS.remove(from: app)
                CustomIconFS.setModificationDate(app, d > 0 ? Date(timeIntervalSince1970: d) : Date())
            }
            return nil
        } catch {
            return "\(error)"
        }
    }

    /// Folders the helper may write into: /Applications plus every user's ~/Applications.
    public static func allowedRoots(homes: [String]) -> [String] {
        ["/Applications"] + homes.map { $0 + "/Applications" }
    }
}
