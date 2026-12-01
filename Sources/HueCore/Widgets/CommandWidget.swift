import Foundation
import CryptoKit

/// A widget described in JSON, for people who don't write Swift. Its data comes from a command the user
/// added (stdout must be JSON) or from an HTTPS URL that returns JSON:
///
///     { "id": "disk", "name": "Disk", "display": "gauge",
///       "command": ["/bin/sh", "-c", "df -k / | awk 'NR==2{print \"{\\\"used\\\":\" $5+0 \"}\"}'"],
///       "value": "used", "max": 100, "unit": "%", "interval": 60, "timeout": 5 }
///
/// Safety rules: Hue runs only commands the user added in Settings, shows the exact command there, runs it
/// directly (no shell unless the command itself is a shell), with a time limit and a cap on output, and only
/// after the user approved that exact command. Editing the command clears the approval.
public struct CommandWidgetSpec: Codable, Hashable, Sendable, Identifiable {
    public enum Display: String, Codable, CaseIterable, Sendable {
        /// A big number with a unit.
        case number
        /// A ring gauge from 0 to `max`.
        case gauge
        /// A line of text.
        case label
        /// A bar chart of a number array.
        case series
    }

    public var id: String
    public var name: String
    public var display: Display
    /// argv: the executable (absolute path) followed by its arguments. Mutually exclusive with `url`.
    public var command: [String]?
    /// An https:// URL returning JSON. Mutually exclusive with `command`.
    public var url: String?
    /// Dotted paths into the JSON (`"data.items.0.count"`). An empty or missing path means the whole document.
    public var value: String?
    public var label: String?
    public var series: String?
    public var unit: String?
    public var max: Double?
    /// Seconds between runs (at least 10).
    public var interval: Double?
    /// Seconds before the command is stopped (0.5...30, default 5).
    public var timeout: Double?
    /// Fingerprint of the command/URL the user approved. Hue refuses to run anything else.
    public var approved: String?

    public init(id: String, name: String, display: Display, command: [String]? = nil, url: String? = nil,
                value: String? = nil, label: String? = nil, series: String? = nil, unit: String? = nil,
                max: Double? = nil, interval: Double? = nil, timeout: Double? = nil, approved: String? = nil) {
        self.id = id; self.name = name; self.display = display; self.command = command; self.url = url
        self.value = value; self.label = label; self.series = series; self.unit = unit; self.max = max
        self.interval = interval; self.timeout = timeout; self.approved = approved
    }

    /// The starting point shown in Settings (disk usage of the startup volume as a gauge).
    public static let exampleJSON = """
    {
      "id": "disk",
      "name": "Disk used",
      "display": "gauge",
      "command": ["/bin/sh", "-c", "df -k / | awk 'NR==2 { printf \\"{\\\\\\"used\\\\\\": %d}\\", $5 }'"],
      "value": "used",
      "unit": "%",
      "max": 100,
      "interval": 120,
      "timeout": 5
    }
    """

    public var effectiveInterval: Double { Swift.max(10, interval ?? 60) }
    public var effectiveTimeout: Double { Swift.min(30, Swift.max(0.5, timeout ?? 5)) }

    /// What the user sees and approves.
    public var sourceDescription: String {
        if let command { return command.map(Self.quote).joined(separator: " ") }
        return url ?? ""
    }

    static func quote(_ arg: String) -> String {
        arg.rangeOfCharacter(from: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'\\$`|&;<>()*?"))) == nil && !arg.isEmpty
            ? arg : "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Hash of exactly what would run.
    public var fingerprint: String {
        let text = (command.map { "cmd\u{0}" + $0.joined(separator: "\u{0}") } ?? "") + "|url\u{0}" + (url ?? "")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public var isApproved: Bool { approved == fingerprint }

    public enum SpecError: LocalizedError, Equatable {
        case noSource, bothSources, relativeExecutable(String), insecureURL(String), invalidJSON(String)
        public var errorDescription: String? {
            switch self {
            case .noSource: L("Add a command or an https:// URL.")
            case .bothSources: L("Use either a command or a URL, not both.")
            case .relativeExecutable(let e): L("Use the full path of the program (e.g. /usr/bin/\(e)).")
            case .insecureURL(let u): L("Only https:// URLs are allowed (\(u)).")
            case .invalidJSON(let m): L("Not a valid widget description: \(m)")
            }
        }
    }

    public func validate() throws {
        let hasCommand = !(command?.isEmpty ?? true)
        let hasURL = !(url?.isEmpty ?? true)
        if hasCommand && hasURL { throw SpecError.bothSources }
        if !hasCommand && !hasURL { throw SpecError.noSource }
        if let exe = command?.first, !exe.hasPrefix("/") { throw SpecError.relativeExecutable(exe) }
        if let u = url, hasURL, URL(string: u)?.scheme?.lowercased() != "https" { throw SpecError.insecureURL(u) }
    }

    /// Parses a pasted JSON description. The approval is never taken from the file.
    public static func decode(_ data: Data) throws -> CommandWidgetSpec {
        do {
            var spec = try JSONDecoder().decode(CommandWidgetSpec.self, from: data)
            spec.approved = nil
            try spec.validate()
            return spec
        } catch let e as SpecError {
            throw e
        } catch let DecodingError.keyNotFound(key, _) {
            throw SpecError.invalidJSON("missing \"\(key.stringValue)\"")
        } catch let DecodingError.dataCorrupted(ctx) {
            throw SpecError.invalidJSON(ctx.debugDescription)
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw SpecError.invalidJSON("wrong type at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))")
        } catch {
            throw SpecError.invalidJSON(error.localizedDescription)
        }
    }
}

/// What a command widget shows.
public struct WidgetValue: Hashable, Sendable, Codable {
    public var number: Double?
    public var label: String?
    public var series: [Double]
    public init(number: Double? = nil, label: String? = nil, series: [Double] = []) {
        self.number = number; self.label = label; self.series = series
    }
}

public enum CommandWidgetOutput {
    public enum ParseError: LocalizedError, Equatable {
        case notJSON, missing(String), notANumber(String), notAList(String)
        public var errorDescription: String? {
            switch self {
            case .notJSON: L("The output is not JSON.")
            case .missing(let p): L("No value at “\(p)”.")
            case .notANumber(let p): L("“\(p)” is not a number.")
            case .notAList(let p): L("“\(p)” is not a list of numbers.")
            }
        }
    }

    /// Follows a dotted path ("a.b.0.c"). Array elements are addressed by index.
    public static func lookup(_ path: String?, in json: Any) -> Any? {
        guard let path, !path.isEmpty else { return json }
        var cur: Any? = json
        for part in path.split(separator: ".").map(String.init) {
            if let dict = cur as? [String: Any] { cur = dict[part] }
            else if let arr = cur as? [Any], let i = Int(part), arr.indices.contains(i) { cur = arr[i] }
            else { return nil }
        }
        return cur
    }

    static func number(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: ""))
        default: return nil
        }
    }

    /// Maps the JSON output onto what the spec displays. A bare number or string as the whole output works too.
    public static func parse(_ data: Data, spec: CommandWidgetSpec) throws -> WidgetValue {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw ParseError.notJSON
        }
        var out = WidgetValue()
        switch spec.display {
        case .number, .gauge:
            let p = spec.value ?? ""
            guard let raw = lookup(p, in: json) else { throw ParseError.missing(p) }
            guard let n = number(raw) else { throw ParseError.notANumber(p) }
            out.number = n
        case .label:
            let p = spec.label ?? spec.value ?? ""
            guard let raw = lookup(p, in: json) else { throw ParseError.missing(p) }
            out.label = (raw as? String) ?? number(raw).map { String(format: "%g", $0) } ?? "\(raw)"
        case .series:
            let p = spec.series ?? spec.value ?? ""
            guard let raw = lookup(p, in: json) else { throw ParseError.missing(p) }
            guard let arr = raw as? [Any] else { throw ParseError.notAList(p) }
            out.series = arr.compactMap(number)
            if out.series.count != arr.count { throw ParseError.notAList(p) }
        }
        // Optional secondary label for number/gauge/series.
        if spec.display != .label, let lp = spec.label, let raw = lookup(lp, in: json) {
            out.label = (raw as? String) ?? number(raw).map { String(format: "%g", $0) }
        }
        return out
    }
}

/// Runs a command with a time limit and an output cap, without a shell.
public enum CommandRunner {
    public enum RunError: LocalizedError, Equatable {
        case notApproved, timedOut(Double), failed(Int32, String), launch(String), tooMuchOutput
        public var errorDescription: String? {
            switch self {
            case .notApproved: L("Approve this command in Hue › Desktop Widgets before it runs.")
            case .timedOut(let t): L("Stopped after \(String(format: "%g", t)) s (time limit).")
            case .failed(let code, let err): (err.isEmpty ? L("Exited with \(code)") : L("Exited with \(code): \(err)"))
            case .launch(let m): L("Could not start: \(m)")
            case .tooMuchOutput: L("Output is larger than 256 KB.")
            }
        }
    }

    public static let maxOutput = 256 * 1024

    /// Runs argv[0] with the rest as arguments. Blocking; call from a background task.
    public static func run(_ argv: [String], timeout: Double) throws -> Data {
        guard let exe = argv.first else { throw RunError.launch("empty command") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = Array(argv.dropFirst())
        // A small, predictable environment: no inherited secrets.
        p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
                         "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8"]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err; p.standardInput = FileHandle.nullDevice

        let lock = NSLock()
        var outData = Data(), errData = Data(), overflow = false
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            lock.lock(); defer { lock.unlock() }
            if outData.count + d.count > maxOutput { overflow = true } else { outData.append(d) }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            lock.lock(); defer { lock.unlock() }
            if errData.count < 4096 { errData.append(d.prefix(4096 - errData.count)) }
        }
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { throw RunError.launch(error.localizedDescription) }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 1) == .timedOut { kill(p.processIdentifier, SIGKILL); _ = done.wait(timeout: .now() + 1) }
            out.fileHandleForReading.readabilityHandler = nil; err.fileHandleForReading.readabilityHandler = nil
            throw RunError.timedOut(timeout)
        }
        out.fileHandleForReading.readabilityHandler = nil; err.fileHandleForReading.readabilityHandler = nil
        // Drain anything left in the pipes.
        let restOut = (try? out.fileHandleForReading.readToEnd()) ?? nil
        let restErr = (try? err.fileHandleForReading.readToEnd()) ?? nil
        lock.lock(); defer { lock.unlock() }
        if let restOut { if outData.count + restOut.count > maxOutput { overflow = true } else { outData.append(restOut) } }
        if let restErr, errData.count < 4096 { errData.append(restErr.prefix(4096 - errData.count)) }
        if overflow { throw RunError.tooMuchOutput }
        guard p.terminationStatus == 0 else {
            throw RunError.failed(p.terminationStatus, String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return outData
    }

    /// Runs an approved spec's command or fetches its URL, then parses the output.
    public static func fetch(_ spec: CommandWidgetSpec, session: URLSession = .shared) async throws -> WidgetValue {
        guard spec.isApproved else { throw RunError.notApproved }
        try spec.validate()
        if let argv = spec.command, !argv.isEmpty {
            let timeout = spec.effectiveTimeout
            let data = try await Task.detached { try run(argv, timeout: timeout) }.value
            return try CommandWidgetOutput.parse(data, spec: spec)
        }
        guard let u = spec.url, let url = URL(string: u) else { throw CommandWidgetSpec.SpecError.noSource }
        var req = URLRequest(url: url, timeoutInterval: spec.effectiveTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await session.data(for: req)
        if data.count > maxOutput { throw RunError.tooMuchOutput }
        return try CommandWidgetOutput.parse(data, spec: spec)
    }
}
