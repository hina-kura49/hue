import SwiftUI
import HueCore

// MARK: - The extension point

/// A desktop widget module. Conform a struct to this protocol, add it to `WidgetRegistry.builtIn`, and Hue
/// takes care of the window, the glass panel, theming, sizes, the settings form and refreshing.
/// See docs/widgets.md for a template.
public protocol HueWidget: Sendable {
    /// What `load` produces and `body` shows. Keep it a small value type.
    associatedtype Value: Sendable
    associatedtype Content: View

    /// Stable identifier, saved in widgets.json (lowercase, e.g. "weather"). Never change it once released.
    var id: String { get }
    /// Name shown in the "Add widget" menu.
    var name: String { get }
    /// One line describing what it shows.
    var summary: String { get }
    /// SF Symbol for the menu.
    var symbol: String { get }
    /// Supported sizes, the first is the default.
    var sizes: [WidgetSize] { get }
    /// Settings the user can change; Hue builds the form from this list.
    var fields: [WidgetField] { get }
    /// Widgets the user clicks (app launchers): their windows always take the mouse and sit above the desktop
    /// icons, even when "Clicks pass through" is on.
    var interactive: Bool { get }

    /// False to draw the content without the glass panel behind it.
    func showsPanel(_ ctx: WidgetContext) -> Bool

    /// Seconds between `load` calls for this instance.
    func refreshInterval(_ ctx: WidgetContext) -> TimeInterval
    /// Called once when the user adds the widget (ask for permissions here, never earlier). Return an error
    /// message to show, or nil.
    func prepare(_ ctx: WidgetContext) async -> String?
    /// Fetches the data. Runs off the main thread; throw to show the error in the widget.
    func load(_ ctx: WidgetContext) async throws -> Value
    /// Demo data for previews and screenshots (no network, no personal data).
    func sample(_ ctx: WidgetContext) -> Value?
    /// The content drawn on the glass panel. `value` is nil until the first load finishes.
    @MainActor @ViewBuilder func body(_ value: Value?, ctx: WidgetContext) -> Content
}

public extension HueWidget {
    func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 60 }
    func prepare(_ ctx: WidgetContext) async -> String? { nil }
    func sample(_ ctx: WidgetContext) -> Value? { nil }
    var fields: [WidgetField] { [] }
    var sizes: [WidgetSize] { [.small, .medium] }
    var interactive: Bool { false }
    func showsPanel(_ ctx: WidgetContext) -> Bool { true }
}

/// One setting in a widget's schema.
public struct WidgetField: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case text(placeholder: String)
        /// Several lines (e.g. a list of repositories).
        case multiline(placeholder: String)
        case number(min: Double, max: Double, step: Double)
        case toggle
        case choice([Choice])
        /// A picture the user imports (stored in Hue's custom-images folder).
        case image
        /// Stored in the Keychain under `key`, never in widgets.json.
        case secret
        /// One of the user's command widgets.
        case commandSpec
    }
    public struct Choice: Hashable, Sendable {
        public var value: String, label: String
        public init(_ value: String, _ label: String) { self.value = value; self.label = label }
    }

    public var key: String
    public var label: String
    public var kind: Kind
    public var defaultValue: String
    public var help: String?
    public var id: String { key }

    public init(_ key: String, _ label: String, _ kind: Kind, default defaultValue: String = "", help: String? = nil) {
        self.key = key; self.label = label; self.kind = kind; self.defaultValue = defaultValue; self.help = help
    }
}

/// Everything a widget needs to know about the instance it is drawing.
public struct WidgetContext: Sendable {
    public var instance: WidgetInstance
    public var theme: WidgetTheme
    public var fields: [WidgetField]
    /// The user's approved command widgets (for the "command" module).
    public var commands: [CommandWidgetSpec]
    /// True when drawing demo data for a screenshot or preview.
    public var isSample: Bool
    /// The user's launcher sets (for the "launcher" module).
    public var launchers: [LauncherSet]

    public init(instance: WidgetInstance, theme: WidgetTheme, fields: [WidgetField], commands: [CommandWidgetSpec] = [],
                isSample: Bool = false, launchers: [LauncherSet] = []) {
        self.instance = instance; self.theme = theme; self.fields = fields; self.commands = commands; self.isSample = isSample
        self.launchers = launchers
    }

    public var size: WidgetSize { instance.size }

    /// The option value, or the field's default.
    public func string(_ key: String) -> String {
        if let v = instance.options[key] { return v }
        return fields.first { $0.key == key }?.defaultValue ?? ""
    }
    public func bool(_ key: String) -> Bool { ["1", "true", "yes", "on"].contains(string(key).lowercased()) }
    public func double(_ key: String) -> Double? { Double(string(key)) }
}

// MARK: - Type erasure and registry

/// A type-erased widget module, so modules with different `Value`s can live in one list.
public struct AnyHueWidget: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let summary: String
    public let symbol: String
    public let sizes: [WidgetSize]
    public let fields: [WidgetField]
    public let interactive: Bool
    private let _showsPanel: @Sendable (WidgetContext) -> Bool
    private let _interval: @Sendable (WidgetContext) -> TimeInterval
    private let _prepare: @Sendable (WidgetContext) async -> String?
    private let _load: @Sendable (WidgetContext) async throws -> any Sendable
    private let _sample: @Sendable (WidgetContext) -> (any Sendable)?
    private let _body: @MainActor @Sendable ((any Sendable)?, WidgetContext) -> AnyView
    private let _encode: @Sendable (any Sendable) -> Data?
    private let _decode: @Sendable (Data) -> (any Sendable)?

    public init<W: HueWidget>(_ w: W) {
        id = w.id; name = w.name; summary = w.summary; symbol = w.symbol; sizes = w.sizes; fields = w.fields
        interactive = w.interactive
        _showsPanel = { w.showsPanel($0) }
        _interval = { w.refreshInterval($0) }
        _prepare = { await w.prepare($0) }
        _load = { try await w.load($0) }
        _sample = { w.sample($0) }
        _body = { value, ctx in AnyView(w.body(value as? W.Value, ctx: ctx)) }
        _encode = { value in
            guard let v = value as? W.Value, let e = v as? any Encodable else { return nil }
            return try? JSONEncoder().encode(e)
        }
        _decode = { data in
            guard let t = W.Value.self as? any Decodable.Type else { return nil }
            return (try? JSONDecoder().decode(t, from: data)) as? W.Value
        }
    }

    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { max(1, _interval(ctx)) }
    public func showsPanel(_ ctx: WidgetContext) -> Bool { _showsPanel(ctx) }
    public func prepare(_ ctx: WidgetContext) async -> String? { await _prepare(ctx) }
    public func load(_ ctx: WidgetContext) async throws -> any Sendable { try await _load(ctx) }
    public func sample(_ ctx: WidgetContext) -> (any Sendable)? { _sample(ctx) }
    @MainActor public func body(_ value: (any Sendable)?, ctx: WidgetContext) -> AnyView { _body(value, ctx) }

    /// JSON for a loaded value, when the module's `Value` is `Codable` (used to hand cached data to the
    /// screen saver, which has no network access or credentials of its own). Nil otherwise.
    public func encodeValue(_ value: any Sendable) -> Data? { _encode(value) }
    /// The inverse of `encodeValue`.
    public func decodeValue(_ data: Data) -> (any Sendable)? { _decode(data) }

    /// Default option values from the schema (secrets excluded).
    public var defaults: [String: String] {
        Dictionary(uniqueKeysWithValues: fields.filter { $0.kind != .secret }.map { ($0.key, $0.defaultValue) })
    }
}

public struct WidgetRegistry: Sendable {
    public enum RegistryError: Error, Equatable { case duplicate(String), invalidID(String) }

    public private(set) var widgets: [AnyHueWidget] = []

    public init() {}

    public init(_ widgets: [AnyHueWidget]) throws {
        for w in widgets { try register(w) }
    }

    /// Adds a module. IDs must be unique, lowercase letters, digits, "-" or ".".
    public mutating func register(_ w: AnyHueWidget) throws {
        let ok = CharacterSet.lowercaseLetters.union(.decimalDigits).union(CharacterSet(charactersIn: "-."))
        guard !w.id.isEmpty, w.id.unicodeScalars.allSatisfy(ok.contains) else { throw RegistryError.invalidID(w.id) }
        guard widget(w.id) == nil else { throw RegistryError.duplicate(w.id) }
        widgets.append(w)
    }

    public func widget(_ id: String) -> AnyHueWidget? { widgets.first { $0.id == id } }

    /// A new instance with the module's default size and options.
    public func makeInstance(_ id: String) -> WidgetInstance? {
        guard let w = widget(id) else { return nil }
        return WidgetInstance(kind: id, size: w.sizes.first ?? .small, options: w.defaults)
    }

    /// The widgets that ship with Hue. Community widgets are added here by pull request.
    public static let builtIn: WidgetRegistry = {
        // swiftlint:disable:next force_try
        try! WidgetRegistry([
            AnyHueWidget(ClockWidget()),
            AnyHueWidget(CalendarWidget()),
            AnyHueWidget(WeatherWidget()),
            AnyHueWidget(SystemWidget()),
            AnyHueWidget(PhotoWidget()),
            AnyHueWidget(GitHubStarsWidget()),
            AnyHueWidget(CCBarWidget()),
            AnyHueWidget(CommandWidget()),
            AnyHueWidget(LauncherWidget()),
            AnyHueWidget(AppIconWidget()),
        ])
    }()
}
