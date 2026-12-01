import Foundation
import AppKit
import HueIconFS

/// Changes icons of apps the user cannot write (root-owned App Store / installer apps).
///
/// Hue prepares each icon in a temporary folder it owns, then runs the bundled `hue-helper` as root through
/// the standard macOS administrator prompt (`do shell script … with administrator privileges`). The user types
/// their password into the system dialog; Hue never sees or stores it. The helper can only install or remove
/// the custom icon of an .app in /Applications or ~/Applications.
public enum AdminIconWriter {
    public enum AdminError: LocalizedError {
        case helperMissing
        case cancelled
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .helperMissing: "The hue-helper tool is missing from Hue.app. Reinstall Hue."
            case .cancelled: "Cancelled. No icons were changed."
            case .failed(let why): why
            }
        }
    }

    public enum Operation {
        case set(path: String, image: CGImage)
        case remove(path: String, modificationDate: Date?)
        public var path: String {
            switch self {
            case .set(let p, _), .remove(let p, _): p
            }
        }
    }

    /// The helper binary: next to the running executable (inside Hue.app, or in .build during development).
    public static var helperURL: URL? {
        if let p = ProcessInfo.processInfo.environment["HUE_HELPER"] { return URL(fileURLWithPath: p) }
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let url = exe.deletingLastPathComponent().appendingPathComponent("hue-helper")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    /// Quotes `s` for /bin/sh.
    public static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Escapes `s` for an AppleScript string literal.
    public static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// The AppleScript that runs the helper with administrator privileges.
    public static func script(helper: String, commands: [HelperCommand], prompt: String) -> String {
        let line = ([helper] + commands.flatMap(\.arguments)).map(shellQuote).joined(separator: " ")
        return "do shell script \"\(appleScriptEscape(line))\" with prompt \"\(appleScriptEscape(prompt))\" with administrator privileges"
    }

    /// Parses the helper's "ok <path>" / "error <path>: why" lines into failures keyed by path.
    public static func parseResults(_ output: String, expected: [String]) -> [String: String] {
        var failures: [String: String] = [:]
        var succeeded = Set<String>()
        for raw in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(raw)
            if line.hasPrefix("ok ") {
                succeeded.insert(String(line.dropFirst(3)))
            } else if line.hasPrefix("error ") {
                let rest = line.dropFirst(6)
                // The path itself can contain ": ", so match it against the expected paths.
                if let p = expected.first(where: { rest.hasPrefix($0 + ": ") }) {
                    failures[p] = String(rest.dropFirst(p.count + 2))
                } else {
                    failures["-"] = String(rest)
                }
            }
        }
        for p in expected where !succeeded.contains(p) && failures[p] == nil {
            failures[p] = failures["-"] ?? "No result from the helper."
        }
        failures["-"] = nil
        return failures
    }

    /// Runs all operations behind one administrator prompt. Returns failures keyed by app path.
    /// Must be called on the main thread (NSAppleScript shows the system dialog on behalf of Hue).
    @MainActor
    public static func perform(_ ops: [Operation]) throws -> [String: String] {
        guard !ops.isEmpty else { return [:] }
        guard let helper = helperURL else { throw AdminError.helperMissing }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("hue-admin-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        var commands: [HelperCommand] = []
        for (i, op) in ops.enumerated() {
            switch op {
            case .set(let path, let image):
                let folder = work.appendingPathComponent("\(i)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // Let AppKit encode the icon into a folder Hue owns; the helper only copies the result.
                guard NSWorkspace.shared.setIcon(IconApplier.iconImage(image), forFile: folder.path, options: []) else {
                    throw AdminError.failed("Could not prepare the icon for \(path).")
                }
                commands.append(.setIcon(app: path, source: folder.path))
            case .remove(let path, let date):
                commands.append(.removeIcon(app: path, modificationDate: date?.timeIntervalSince1970 ?? 0))
            }
        }
        let n = Set(ops.map(\.path)).count
        let prompt = "Hue wants to change the icon of \(n) app\(n == 1 ? "" : "s") owned by the system."
        let source = script(helper: helper.path, commands: commands, prompt: prompt)
        var errorInfo: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&errorInfo) else {
            let code = errorInfo?[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -128 { throw AdminError.cancelled }
            throw AdminError.failed(errorInfo?[NSAppleScript.errorMessage] as? String ?? "The administrator prompt failed.")
        }
        return parseResults(result.stringValue ?? "", expected: ops.map(\.path))
    }
}
