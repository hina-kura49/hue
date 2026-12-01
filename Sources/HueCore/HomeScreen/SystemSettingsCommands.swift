import Foundation

/// One command Hue runs to change (or restore) a macOS setting. Kept as data so a dry run can show the exact
/// commands and tests can check them without touching the Mac.
public struct SystemCommand: Hashable, Sendable, CustomStringConvertible {
    public var executable: String
    public var arguments: [String]
    public init(_ executable: String, _ arguments: [String]) { self.executable = executable; self.arguments = arguments }

    public static func defaults(_ args: String...) -> SystemCommand { SystemCommand("/usr/bin/defaults", args) }
    public static func killall(_ process: String) -> SystemCommand { SystemCommand("/usr/bin/killall", [process]) }

    /// The command as you would type it in Terminal.
    public var description: String {
        ([(executable as NSString).lastPathComponent] + arguments.map(Self.quote)).joined(separator: " ")
    }

    static func quote(_ s: String) -> String {
        s.allSatisfy({ $0.isLetter || $0.isNumber || "-_./:+=@".contains($0) }) && !s.isEmpty ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Runs system commands. The real one starts processes; tests pass a recorder.
public protocol SystemCommandRunner {
    /// Returns the exit status and standard output.
    @discardableResult func run(_ command: SystemCommand) throws -> (status: Int32, output: Data)
}

public struct ProcessCommandRunner: SystemCommandRunner {
    public init() {}
    public func run(_ command: SystemCommand) throws -> (status: Int32, output: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: command.executable)
        p.arguments = command.arguments
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }
}

/// Collects commands instead of running them (dry runs and tests). `responses` answers reads.
public final class RecordingCommandRunner: SystemCommandRunner {
    public private(set) var commands: [SystemCommand] = []
    public var responses: [SystemCommand: (Int32, Data)] = [:]
    public init() {}
    public func run(_ command: SystemCommand) throws -> (status: Int32, output: Data) {
        commands.append(command)
        let r = responses[command] ?? (0, Data())
        return (r.0, r.1)
    }
}

public enum SystemCommandError: LocalizedError {
    case failed(SystemCommand, Int32)
    public var errorDescription: String? {
        switch self {
        case .failed(let c, let s): L("“\(c.description)” failed (exit \(Int(s))).")
        }
    }
}

extension SystemCommandRunner {
    func check(_ command: SystemCommand) throws -> Data {
        let r = try run(command)
        guard r.status == 0 else { throw SystemCommandError.failed(command, r.status) }
        return r.output
    }
}

// MARK: - Desktop files (Finder's CreateDesktop)

/// Hides the files on the desktop by turning off Finder's desktop (`CreateDesktop`), and puts back exactly the
/// value it had before: on, off, or not set at all.
public enum DesktopFiles {
    public static let domain = "com.apple.finder"
    public static let key = "CreateDesktop"

    /// What `CreateDesktop` was before Hue changed it.
    public enum Previous: Codable, Hashable, Sendable {
        case unset
        case bool(Bool)
        /// Some other value, written back as a string.
        case string(String)
    }

    public static var readCommand: SystemCommand { .defaults("read", domain, key) }

    /// Reads the current value (`defaults read` fails when the key is not set).
    public static func current(runner: SystemCommandRunner) -> Previous {
        guard let r = try? runner.run(readCommand), r.status == 0 else { return .unset }
        return parse(String(decoding: r.output, as: UTF8.self))
    }

    static func parse(_ text: String) -> Previous {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "0", "false", "no": return .bool(false)
        case "1", "true", "yes": return .bool(true)
        case let s: return .string(s)
        }
    }

    public static func hideCommands() -> [SystemCommand] {
        [.defaults("write", domain, key, "-bool", "false"), .killall("Finder")]
    }

    public static func restoreCommands(_ previous: Previous) -> [SystemCommand] {
        let write: SystemCommand
        switch previous {
        case .unset: write = .defaults("delete", domain, key)
        case .bool(let b): write = .defaults("write", domain, key, "-bool", b ? "true" : "false")
        case .string(let s): write = .defaults("write", domain, key, "-string", s)
        }
        return [write, .killall("Finder")]
    }

    /// Hides the desktop files and returns the value to restore later.
    public static func hide(runner: SystemCommandRunner) throws -> Previous {
        let previous = current(runner: runner)
        for c in hideCommands() { _ = try runner.run(c) }
        return previous
    }

    public static func restore(_ previous: Previous, runner: SystemCommandRunner) throws {
        for c in restoreCommands(previous) { _ = try runner.run(c) }
    }
}
