import Foundation

/// A global keyboard shortcut: a virtual key code plus modifiers. Saved as readable text such as
/// "control+option+space"; shown as "⌃⌥Space".
public struct Hotkey: Hashable, Sendable, Codable, CustomStringConvertible {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// Carbon modifier bits (cmdKey, shiftKey, optionKey, controlKey) for RegisterEventHotKey.
        public var carbon: UInt32 {
            (contains(.command) ? 0x100 : 0) | (contains(.shift) ? 0x200 : 0) | (contains(.option) ? 0x800 : 0)
                | (contains(.control) ? 0x1000 : 0)
        }
        public init(carbon: UInt32) {
            var m: Modifiers = []
            if carbon & 0x100 != 0 { m.insert(.command) }
            if carbon & 0x200 != 0 { m.insert(.shift) }
            if carbon & 0x800 != 0 { m.insert(.option) }
            if carbon & 0x1000 != 0 { m.insert(.control) }
            self = m
        }
        /// NSEvent.ModifierFlags raw bits (control 1<<18, option 1<<19, shift 1<<17, command 1<<20).
        public init(cocoa: UInt) {
            var m: Modifiers = []
            if cocoa & (1 << 18) != 0 { m.insert(.control) }
            if cocoa & (1 << 19) != 0 { m.insert(.option) }
            if cocoa & (1 << 17) != 0 { m.insert(.shift) }
            if cocoa & (1 << 20) != 0 { m.insert(.command) }
            self = m
        }

        public var symbols: String {
            (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "") + (contains(.shift) ? "⇧" : "")
                + (contains(.command) ? "⌘" : "")
        }
    }

    public var keyCode: UInt32
    public var modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) { self.keyCode = keyCode; self.modifiers = modifiers }

    /// ⌃⌥⌘Space: Hue's default for the Home overlay (⌃⌥Space is taken by macOS input source switching on many Macs).
    public static let defaultHome = Hotkey(keyCode: 49, modifiers: [.control, .option, .command])

    // MARK: Keys

    /// Virtual key codes (kVK_…) and their names. The first name is used for display and saving.
    static let keys: [(code: UInt32, names: [String])] = {
        var k: [(UInt32, [String])] = [
            (49, ["Space", "spc"]), (36, ["Return", "enter", "↩"]), (48, ["Tab", "⇥"]), (53, ["Escape", "esc", "⎋"]),
            (51, ["Delete", "backspace", "⌫"]), (117, ["ForwardDelete", "del", "⌦"]),
            (123, ["Left", "←"]), (124, ["Right", "→"]), (125, ["Down", "↓"]), (126, ["Up", "↑"]),
            (115, ["Home", "↖"]), (119, ["End", "↘"]), (116, ["PageUp", "⇞"]), (121, ["PageDown", "⇟"]),
            (50, ["`", "grave", "backtick"]), (27, ["-", "minus"]), (24, ["=", "equal", "equals"]),
            (33, ["[", "leftbracket"]), (30, ["]", "rightbracket"]), (42, ["\\", "backslash"]),
            (41, [";", "semicolon"]), (39, ["'", "quote"]), (43, [",", "comma"]), (47, [".", "period"]), (44, ["/", "slash"]),
        ]
        let letters: [(String, UInt32)] = [("A", 0), ("S", 1), ("D", 2), ("F", 3), ("H", 4), ("G", 5), ("Z", 6), ("X", 7),
                                           ("C", 8), ("V", 9), ("B", 11), ("Q", 12), ("W", 13), ("E", 14), ("R", 15),
                                           ("Y", 16), ("T", 17), ("O", 31), ("U", 32), ("I", 34), ("P", 35), ("L", 37),
                                           ("J", 38), ("K", 40), ("N", 45), ("M", 46)]
        k += letters.map { ($0.1, [$0.0]) }
        let digits: [(String, UInt32)] = [("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26),
                                          ("8", 28), ("9", 25), ("0", 29)]
        k += digits.map { ($0.1, [$0.0]) }
        let f: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        k += f.enumerated().map { ($0.element, ["F\($0.offset + 1)"]) }
        return k
    }()

    public static func keyName(_ code: UInt32) -> String? { keys.first { $0.code == code }?.names.first }

    static func keyCode(named raw: String) -> UInt32? {
        let n = raw.lowercased()
        return keys.first { $0.names.contains { $0.lowercased() == n } }?.code
    }

    /// F1…F20.
    public var isFunctionKey: Bool { Self.keyName(keyCode).map { $0.count > 1 && $0.hasPrefix("F") } ?? false }

    // MARK: Text

    /// "⌃⌥Space".
    public var display: String { modifiers.symbols + (Self.keyName(keyCode) ?? "#\(keyCode)") }
    public var description: String { display }

    /// "control+option+space": the saved form.
    public var storageString: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("control") }
        if modifiers.contains(.option) { parts.append("option") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("command") }
        parts.append((Self.keyName(keyCode) ?? "#\(keyCode)").lowercased())
        return parts.joined(separator: "+")
    }

    /// Reads "control+option+space", "ctrl-opt-space", "⌃⌥Space", "cmd shift K", "#49"… Nil when the key is unknown
    /// or a part is not a modifier.
    public static func parse(_ text: String) -> Hotkey? {
        var s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        var mods: Modifiers = []
        // Leading symbols: ⌃⌥⇧⌘.
        let symbolMods: [Character: Modifiers] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]
        while let c = s.first, let m = symbolMods[c] { mods.insert(m); s.removeFirst() }
        // "+", "-" and spaces separate parts; a trailing "-" after a separator is the minus key itself.
        var trailingMinus = false
        if s == "-" || s.hasSuffix("+-") || s.hasSuffix("--") || s.hasSuffix(" -") { trailingMinus = true; s.removeLast() }
        var parts = s.split(whereSeparator: { "+- ".contains($0) }).map(String.init)
        if trailingMinus { parts.append("-") }
        guard let keyPart = parts.popLast() else { return nil }
        let names: [String: Modifiers] = ["control": .control, "ctrl": .control, "ctl": .control, "option": .option, "opt": .option,
                                          "alt": .option, "shift": .shift, "command": .command, "cmd": .command]
        for p in parts {
            guard let m = names[p.lowercased()] else { return nil }
            mods.insert(m)
        }
        if keyPart.hasPrefix("#"), let code = UInt32(keyPart.dropFirst()) { return Hotkey(keyCode: code, modifiers: mods) }
        guard let code = keyCode(named: keyPart) else { return nil }
        return Hotkey(keyCode: code, modifiers: mods)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let h = Hotkey.parse(s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown shortcut “\(s)”")
        }
        self = h
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(storageString)
    }
}

/// The Home overlay's shortcut setting.
public struct HotkeySetting: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var hotkey: Hotkey
    public init(enabled: Bool = true, hotkey: Hotkey = .defaultHome) { self.enabled = enabled; self.hotkey = hotkey }

    private enum CodingKeys: String, CodingKey { case enabled, hotkey }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        hotkey = (try? c.decodeIfPresent(Hotkey.self, forKey: .hotkey)) ?? .defaultHome
    }
}

// MARK: - Conflicts

/// A shortcut macOS itself uses (from the Keyboard Shortcuts settings).
public struct SystemShortcut: Hashable, Sendable {
    public var hotkey: Hotkey
    public var name: String
    public var enabled: Bool
    public init(hotkey: Hotkey, name: String, enabled: Bool = true) { self.hotkey = hotkey; self.name = name; self.enabled = enabled }

    /// Names for macOS's default shortcuts, so a conflict can say what it is.
    public static var knownNames: [Hotkey: String] {
        func k(_ code: UInt32, _ m: Hotkey.Modifiers) -> Hotkey { Hotkey(keyCode: code, modifiers: m) }
        return [
            k(49, [.control]): L("Select the previous input source"),
            k(49, [.control, .option]): L("Select the next input source"),
            k(49, [.command]): L("Spotlight"),
            k(49, [.command, .option]): L("Finder search window"),
            k(49, [.control, .command]): L("Emoji & Symbols"),
            k(126, [.control]): L("Mission Control"),
            k(125, [.control]): L("Application windows"),
            k(123, [.control]): L("Move one space left"),
            k(124, [.control]): L("Move one space right"),
            k(20, [.command, .shift]): L("Screenshot"),
            k(21, [.command, .shift]): L("Screenshot"),
            k(23, [.command, .shift]): L("Screenshot"),
        ]
    }

    /// Entries of Carbon's CopySymbolicHotKeys (kHISymbolicHotKeyCode / …Modifiers / …Enabled).
    public static func fromSymbolicHotKeys(_ entries: [[String: Any]]) -> [SystemShortcut] {
        entries.compactMap { d in
            guard let code = (d["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value, code != 65535,
                  let mods = (d["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value else { return nil }
            let enabled = (d["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue ?? true
            let h = Hotkey(keyCode: code, modifiers: Hotkey.Modifiers(carbon: mods))
            return SystemShortcut(hotkey: h, name: knownNames[h] ?? L("a macOS keyboard shortcut"), enabled: enabled)
        }
    }
}

public enum HotkeyProblem: Hashable, Sendable {
    /// Needs ⌃, ⌥ or ⌘ (F13–F20 may stand alone); otherwise it would fire while typing.
    case needsModifier
    /// Taken by macOS and not changeable in System Settings (⌘Tab, ⌘Q…).
    case reserved(String)
    /// The same shortcut is turned on in System Settings › Keyboard › Keyboard Shortcuts.
    case system(String)
    /// macOS refused to register it (usually another app already uses it).
    case unavailable

    public var message: String {
        switch self {
        case .needsModifier: L("Add Control, Option or Command, so the shortcut doesn't fire while you type.")
        case .reserved(let name): L("macOS keeps this shortcut for “\(name)”.")
        case .system(let name): L("macOS uses this shortcut for “\(name)”. Pick another one, or turn that shortcut off in System Settings › Keyboard › Keyboard Shortcuts.")
        case .unavailable: L("Another app already uses this shortcut.")
        }
    }

    /// Problems that make the shortcut unusable (a system conflict only warns: the user may turn that off).
    public var isBlocking: Bool {
        switch self {
        case .needsModifier, .reserved, .unavailable: true
        case .system: false
        }
    }
}

public enum HotkeyCheck {
    /// Shortcuts macOS keeps for itself.
    public static var reserved: [Hotkey: String] {
        func k(_ code: UInt32, _ m: Hotkey.Modifiers) -> Hotkey { Hotkey(keyCode: code, modifiers: m) }
        return [
            k(48, [.command]): L("Switch apps"), k(48, [.command, .shift]): L("Switch apps"),
            k(12, [.command]): L("Quit"), k(13, [.command]): L("Close window"), k(4, [.command]): L("Hide"),
            k(46, [.command]): L("Minimize"), k(50, [.command]): L("Switch windows"),
            k(53, [.command, .option]): L("Force Quit"), k(12, [.control, .command]): L("Lock Screen"),
        ]
    }

    public static func problems(_ h: Hotkey, system: [SystemShortcut]) -> [HotkeyProblem] {
        var out: [HotkeyProblem] = []
        let strong = h.modifiers.intersection([.control, .option, .command])
        if strong.isEmpty && !(h.isFunctionKey && Hotkey.keyName(h.keyCode).flatMap { Int($0.dropFirst()) }.map { $0 >= 13 } == true) {
            out.append(.needsModifier)
        }
        if let name = reserved[h] { out.append(.reserved(name)) }
        if let s = system.first(where: { $0.enabled && $0.hotkey == h }) { out.append(.system(s.name)) }
        return out
    }

    /// Alternatives offered when the chosen shortcut conflicts, in order of preference.
    public static let candidates: [Hotkey] = [
        .defaultHome,
        Hotkey(keyCode: 49, modifiers: [.control, .option]),
        Hotkey(keyCode: 49, modifiers: [.option, .shift]),
        Hotkey(keyCode: 4, modifiers: [.control, .option]),
        Hotkey(keyCode: 4, modifiers: [.control, .option, .command]),
        Hotkey(keyCode: 79, modifiers: []),
    ]

    /// The first candidate without any problem, skipping `except` and `taken` (shortcuts that failed to register).
    public static func suggestion(system: [SystemShortcut], except: Hotkey? = nil, taken: Set<Hotkey> = []) -> Hotkey {
        candidates.first { $0 != except && !taken.contains($0) && problems($0, system: system).isEmpty } ?? candidates[1]
    }
}
