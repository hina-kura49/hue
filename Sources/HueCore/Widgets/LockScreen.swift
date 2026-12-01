import Foundation
import CoreGraphics

/// How a widget appears in Hue's screen saver, which anyone at a locked Mac can see.
public enum LockVisibility: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The widget with its data.
    case show
    /// Only the widget's name and a non-identifying summary (e.g. "3 events today"); no titles or numbers.
    case redacted
    /// Not shown, and its data is never written to the screen saver's files.
    case hidden

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .show: L("Show")
        case .redacted: L("Redacted")
        case .hidden: L("Hide")
        }
    }
}

/// The per-widget "Show on lock screen saver" setting. Stored in the instance's options under `optionKey`.
public enum LockPrivacy {
    public static let optionKey = "lockscreen"

    /// Widgets that show nothing personal default to visible: clock, weather, system and the user's own photo.
    public static let visibleByDefault: Set<String> = ["clock", "weather", "system", "photo"]
    /// Widgets with a harmless summary default to redacted (calendar shows a count, never titles).
    public static let redactedByDefault: Set<String> = ["calendar"]

    /// The default for a widget kind. Everything not listed (ccbar usage, GitHub, custom JSON, community
    /// widgets) is hidden until the user turns it on.
    public static func defaultVisibility(for kind: String) -> LockVisibility {
        if visibleByDefault.contains(kind) { return .show }
        if redactedByDefault.contains(kind) { return .redacted }
        return .hidden
    }

    public static func visibility(of instance: WidgetInstance) -> LockVisibility {
        instance.options[optionKey].flatMap(LockVisibility.init(rawValue:)) ?? defaultVisibility(for: instance.kind)
    }

    public static func set(_ v: LockVisibility, on instance: inout WidgetInstance) {
        instance.options[optionKey] = v.rawValue
    }
}

/// Settings of the lock screen saver, saved with the widget board.
public struct SaverSettings: Codable, Hashable, Sendable {
    public enum Source: String, Codable, CaseIterable, Sendable, Identifiable {
        /// The user's desktop widgets (filtered by each widget's lock screen setting).
        case desktop
        /// A large clock only.
        case clock
        /// A clock, the weather and system stats.
        case clockWeather
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .desktop: L("My desktop widgets")
            case .clock: L("Preset: Big clock")
            case .clockWeather: L("Preset: Clock, weather and system")
            }
        }
    }
    public enum Arrangement: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Same positions as on the desktop.
        case desktop
        /// Grouped in the middle of the screen.
        case centered
        public var id: String { rawValue }
        public var label: String { self == .desktop ? L("Same as desktop") : L("Centered") }
    }
    public enum Backdrop: String, Codable, CaseIterable, Sendable, Identifiable {
        /// A blurred copy of the current wallpaper.
        case wallpaper
        /// Hue's soft gradient.
        case gradient
        public var id: String { rawValue }
        public var label: String { self == .wallpaper ? L("Blurred wallpaper") : L("Gradient") }
    }

    public var source: Source = .desktop
    public var arrangement: Arrangement = .centered
    public var backdrop: Backdrop = .wallpaper

    public init(source: Source = .desktop, arrangement: Arrangement = .centered, backdrop: Backdrop = .wallpaper) {
        self.source = source; self.arrangement = arrangement; self.backdrop = backdrop
    }

    enum CodingKeys: String, CodingKey { case source, arrangement, backdrop }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.decodeIfPresent(Source.self, forKey: .source)) ?? .desktop
        arrangement = (try? c.decodeIfPresent(Arrangement.self, forKey: .arrangement)) ?? .centered
        backdrop = (try? c.decodeIfPresent(Backdrop.self, forKey: .backdrop)) ?? .wallpaper
    }
}

/// Pure layout math for the saver.
public enum SaverArrangement {
    /// Top-left corners for `sizes` packed in centered rows (at most `maxRowWidth` wide) in the middle of `canvas`.
    public static func centered(_ sizes: [CGSize], in canvas: CGSize, gap: Double = 24, maxRowWidth: Double? = nil) -> [CGPoint] {
        guard !sizes.isEmpty else { return [] }
        let limit = maxRowWidth ?? max(canvas.width * 0.7, sizes.map(\.width).max() ?? 0)
        var rows: [[Int]] = [[]]
        var width = 0.0
        for (i, s) in sizes.enumerated() {
            let add = (rows[rows.count - 1].isEmpty ? 0 : gap) + s.width
            if !rows[rows.count - 1].isEmpty && width + add > limit {
                rows.append([i]); width = s.width
            } else {
                rows[rows.count - 1].append(i); width += add
            }
        }
        let heights = rows.map { $0.map { sizes[$0].height }.max() ?? 0 }
        let total = heights.reduce(0, +) + gap * Double(rows.count - 1)
        var y = (canvas.height - total) / 2
        var out = [CGPoint](repeating: .zero, count: sizes.count)
        for (r, row) in rows.enumerated() {
            let rowWidth = row.map { sizes[$0].width }.reduce(0, +) + gap * Double(row.count - 1)
            var x = (canvas.width - rowWidth) / 2
            for i in row {
                out[i] = CGPoint(x: x, y: y + (heights[r] - sizes[i].height) / 2)
                x += sizes[i].width + gap
            }
            y += heights[r] + gap
        }
        return out
    }

    /// A slow Lissajous drift (points) so nothing stays on the same pixels; full cycle is several minutes.
    public static func drift(at t: TimeInterval, amplitude: Double = 28) -> CGSize {
        CGSize(width: amplitude * sin(t / 97 * 2 * .pi / 4), height: amplitude * 0.7 * sin(t / 131 * 2 * .pi / 4 + 1))
    }
}
