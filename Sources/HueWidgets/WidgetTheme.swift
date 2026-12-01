import SwiftUI
import AppKit
import HueCore

/// Colors and glass settings for widgets, derived from a Hue icon theme so the desktop matches the icons.
public struct WidgetTheme: Hashable, Sendable {
    public var id: String
    public var name: String
    /// Color laid over the glass (alpha = how strongly).
    public var tint: RGBA
    /// Gradient over the tint, top to bottom (a soft sheen).
    public var sheenTop: RGBA
    public var sheenBottom: RGBA
    public var text: RGBA
    public var secondaryText: RGBA
    /// Accent for gauges and charts (two-stop gradient).
    public var accent: RGBA
    public var accent2: RGBA
    /// Brightness of the rim highlight (0...1).
    public var rim: Double
    /// Use the darker system glass.
    public var dark: Bool

    public var textColor: Color { text.color }
    public var secondaryColor: Color { secondaryText.color }
    public var accentGradient: LinearGradient {
        LinearGradient(colors: [accent.color, accent2.color], startPoint: .leading, endPoint: .trailing)
    }

    /// Theme ids that can be picked as the active theme or a per-widget override.
    public static let choices: [(id: String, name: String)] = [
        ("clear", L("Clear")), ("clear-dark", L("Clear Dark")), ("tinted", L("Tinted")), ("dark", L("Dark")),
        ("mono", L("Mono")), ("pastel", L("Pastel")), ("ghostty-dark", L("Ghostty Dark")), ("metal", L("Metal")),
    ]

    public static func named(_ id: String?) -> WidgetTheme {
        if let id, let (pid, _) = PhotoTheme.parseThemeID(id), let photo = PhotoThemeStore.shared.theme(id: pid) {
            return fromPhoto(photo)
        }
        if let id, id.hasPrefix("glass-") { return named("clear") }
        return switch id {
        case "clear-dark":
            WidgetTheme(id: "clear-dark", name: L("Clear Dark"), tint: RGBA(0.05, 0.05, 0.08, 0.38),
                        sheenTop: RGBA(1, 1, 1, 0.10), sheenBottom: RGBA(1, 1, 1, 0.0), text: .white,
                        secondaryText: RGBA(1, 1, 1, 0.66), accent: RGBA(hex: "#7ee0d2"), accent2: RGBA(hex: "#a4b8ff"),
                        rim: 0.45, dark: true)
        case "tinted":
            WidgetTheme(id: "tinted", name: L("Tinted"), tint: Theme.tintedColor.withAlpha(0.20),
                        sheenTop: RGBA(1, 1, 1, 0.20), sheenBottom: Theme.tintedColor.withAlpha(0.06), text: .white,
                        secondaryText: RGBA(1, 0.95, 0.88, 0.75), accent: Theme.tintedColor, accent2: RGBA(hex: "#ff7a59"),
                        rim: 0.6, dark: false)
        case "dark":
            WidgetTheme(id: "dark", name: L("Dark"), tint: RGBA(0.06, 0.06, 0.07, 0.62),
                        sheenTop: RGBA(1, 1, 1, 0.07), sheenBottom: RGBA(0, 0, 0, 0.1), text: .white,
                        secondaryText: RGBA(1, 1, 1, 0.6), accent: RGBA(hex: "#64d2ff"), accent2: RGBA(hex: "#30d158"),
                        rim: 0.3, dark: true)
        case "mono":
            WidgetTheme(id: "mono", name: L("Mono"), tint: RGBA(0.5, 0.5, 0.52, 0.18),
                        sheenTop: RGBA(1, 1, 1, 0.16), sheenBottom: RGBA(1, 1, 1, 0.02), text: .white,
                        secondaryText: RGBA(1, 1, 1, 0.7), accent: RGBA(0.95, 0.95, 0.95), accent2: RGBA(0.62, 0.62, 0.64),
                        rim: 0.5, dark: false)
        case "pastel":
            WidgetTheme(id: "pastel", name: L("Pastel"), tint: RGBA(hex: "#f4c6e7").withAlpha(0.20),
                        sheenTop: RGBA(hex: "#c9e7ff").withAlpha(0.22), sheenBottom: RGBA(hex: "#ffd9c9").withAlpha(0.12),
                        text: .white, secondaryText: RGBA(1, 1, 1, 0.78), accent: RGBA(hex: "#8fe3cf"),
                        accent2: RGBA(hex: "#f7a8c8"), rim: 0.6, dark: false)
        case "ghostty-dark":
            WidgetTheme(id: "ghostty-dark", name: L("Ghostty Dark"), tint: RGBA(hex: "#1d1f26").withAlpha(0.66),
                        sheenTop: RGBA(hex: "#d8dee9").withAlpha(0.08), sheenBottom: RGBA(0, 0, 0, 0.05),
                        text: RGBA(hex: "#d8dee9"), secondaryText: RGBA(hex: "#d8dee9").withAlpha(0.6),
                        accent: RGBA(hex: "#88c0d0"), accent2: RGBA(hex: "#b48ead"), rim: 0.25, dark: true)
        case "metal":
            WidgetTheme(id: "metal", name: L("Metal"), tint: RGBA(0.78, 0.8, 0.84, 0.42),
                        sheenTop: RGBA(1, 1, 1, 0.45), sheenBottom: RGBA(0.35, 0.37, 0.42, 0.25), text: .white,
                        secondaryText: RGBA(1, 1, 1, 0.78), accent: RGBA(hex: "#ffffff"), accent2: RGBA(hex: "#a8b4c8"),
                        rim: 0.85, dark: false)
        default:
            WidgetTheme(id: "clear", name: L("Clear"), tint: RGBA(1, 1, 1, 0.10),
                        sheenTop: RGBA(1, 1, 1, 0.16), sheenBottom: RGBA(1, 1, 1, 0.03), text: .white,
                        secondaryText: RGBA(1, 1, 1, 0.72), accent: RGBA(hex: "#6fd6c4"), accent2: RGBA(hex: "#9fe6a0"),
                        rim: 0.6, dark: false)
        }
    }

    /// Widget glass in a photo theme's colors.
    public static func fromPhoto(_ p: PhotoTheme) -> WidgetTheme {
        let accent2 = p.colors.filter { $0.hex != p.accent }.max { a, b in a.hsbComponentsPublic.s < b.hsbComponentsPublic.s } ?? p.tintColor
        return WidgetTheme(id: p.themeID(.tint), name: p.name, tint: p.glassTintColor.withAlpha(p.isDark ? 0.30 : 0.18),
                           sheenTop: RGBA(1, 1, 1, p.isDark ? 0.10 : 0.18), sheenBottom: p.accentColor.withAlpha(0.08), text: .white,
                           secondaryText: RGBA(1, 1, 1, 0.72), accent: p.accentColor, accent2: accent2.mixed(with: .white, 0.2),
                           rim: p.isDark ? 0.4 : 0.6, dark: p.isDark)
    }

    /// The theme in use: the last Hue theme applied to icons (or Clear).
    public static let activeKey = "activeTheme"
    public static var activeID: String {
        let id = UserDefaults.standard.string(forKey: activeKey) ?? "clear"
        return id == "original" ? "clear" : id
    }
}

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}

// MARK: - Glass panel

/// How the panel's glass gets what is behind it: the live system material on the desktop, or a pre-blurred
/// picture (used for screenshots, where the real window server blur isn't available).
public enum WidgetBackdrop: Sendable {
    case live
    case image(CGImage)
}

private struct BackdropKey: EnvironmentKey { static let defaultValue: WidgetBackdrop = .live }
public extension EnvironmentValues {
    var widgetBackdrop: WidgetBackdrop {
        get { self[BackdropKey.self] }
        set { self[BackdropKey.self] = newValue }
    }
}

/// The frosted, rounded Liquid Glass panel every widget sits on.
public struct GlassPanel<Content: View>: View {
    let theme: WidgetTheme
    let cornerRadius: CGFloat
    let background: NSImage?
    let content: Content
    @Environment(\.widgetBackdrop) private var backdrop

    public init(theme: WidgetTheme, cornerRadius: CGFloat = 26, background: NSImage? = nil, @ViewBuilder content: () -> Content) {
        self.theme = theme; self.cornerRadius = cornerRadius; self.background = background; self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .foregroundStyle(theme.textColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    switch backdrop {
                    case .live: LiveGlass(theme: theme, cornerRadius: cornerRadius)
                    case .image(let img): Image(decorative: img, scale: 1).resizable()
                    }
                    shape.fill(theme.tint.color)
                    if let background {
                        Image(nsImage: background).resizable().aspectRatio(contentMode: .fill).opacity(0.9)
                        LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    }
                    LinearGradient(colors: [theme.sheenTop.color, theme.sheenBottom.color], startPoint: .top, endPoint: .bottom)
                    // Soft light pooling in the top-left corner, like the reference glass.
                    RadialGradient(colors: [.white.opacity(0.16 * theme.rim), .clear], center: .topLeading,
                                   startRadius: 0, endRadius: 220)
                }
                .clipShape(shape)
            }
            .overlay {
                // Thin bright rim: strongest at the top-left, fading at the bottom-right.
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.75 * theme.rim), .white.opacity(0.12 * theme.rim),
                                                           .white.opacity(0.35 * theme.rim)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .clipShape(shape)
    }
}

/// System glass behind the panel: SwiftUI's Liquid Glass on macOS 26+, a behind-window blur before that.
struct LiveGlass: View {
    let theme: WidgetTheme
    let cornerRadius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(theme.dark ? .regular : .clear, in: shape)
        } else {
            VisualEffectBlur(material: theme.dark ? .hudWindow : .underWindowBackground).clipShape(shape)
        }
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

// MARK: - Building blocks (gauges, bars, pills) in the reference style

/// A 270° ring gauge with a gradient stroke and a centered label.
public struct GlassGauge: View {
    let value: Double
    let label: String
    let caption: String?
    let theme: WidgetTheme
    var colors: [Color]? = nil
    var lineWidth: CGFloat = 9

    public init(value: Double, label: String, caption: String? = nil, theme: WidgetTheme, colors: [Color]? = nil, lineWidth: CGFloat = 9) {
        self.value = value; self.label = label; self.caption = caption; self.theme = theme; self.colors = colors; self.lineWidth = lineWidth
    }

    public var body: some View {
        let v = min(max(value, 0), 1)
        let grad = AngularGradient(colors: colors ?? [theme.accent.color, theme.accent2.color],
                                   center: .center, startAngle: .degrees(135), endAngle: .degrees(135 + 270))
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * v)
                .stroke(grad, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(135))
                .shadow(color: (colors?.first ?? theme.accent.color).opacity(0.35), radius: 4)
            VStack(spacing: 0) {
                Text(label).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                if let caption { Text(caption).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.secondaryColor) }
            }
        }
        .padding(lineWidth / 2)
    }
}

/// Rounded white bars like the reference's "Sales Trend" chart.
public struct GlassBars: View {
    let values: [Double]
    let labels: [String]?
    let theme: WidgetTheme
    var highlightLast = false

    public init(values: [Double], labels: [String]? = nil, theme: WidgetTheme, highlightLast: Bool = false) {
        self.values = values; self.labels = labels; self.theme = theme; self.highlightLast = highlightLast
    }

    public var body: some View {
        let lo = min(0, values.min() ?? 0), hi = max(values.max() ?? 1, lo + 1e-9)
        GeometryReader { geo in
            let n = max(values.count, 1)
            let labelH: CGFloat = labels == nil ? 0 : 14
            let barW = max(3, min(12, geo.size.width / CGFloat(n) * 0.42))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(values.indices, id: \.self) { i in
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(highlightLast && i == n - 1 ? 0.95 : 0.55)],
                                                 startPoint: .top, endPoint: .bottom))
                            .overlay(highlightLast && i == n - 1 ? Capsule().fill(theme.accentGradient).opacity(0.85) : nil)
                            .frame(width: barW, height: max(barW, (geo.size.height - labelH - 4) * CGFloat((values[i] - lo) / (hi - lo))))
                        if let labels {
                            Text(labels.indices.contains(i) ? labels[i] : "").font(.system(size: 9, weight: .medium))
                                .foregroundStyle(theme.secondaryColor).frame(height: labelH).lineLimit(1).fixedSize()
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// A translucent pill (the reference's toggles and buttons).
public struct GlassPill: View {
    let text: String
    let symbol: String?
    let selected: Bool
    public init(_ text: String, symbol: String? = nil, selected: Bool = false) {
        self.text = text; self.symbol = symbol; self.selected = selected
    }
    public var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10).padding(.vertical, 4)
        .foregroundStyle(selected ? Color.black.opacity(0.75) : .white)
        .background(Capsule().fill(.white.opacity(selected ? 0.85 : 0.14)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
    }
}

/// Small header used by most widgets.
public struct WidgetHeader: View {
    let title: String
    let symbol: String
    let theme: WidgetTheme
    public init(_ title: String, symbol: String, theme: WidgetTheme) { self.title = title; self.symbol = symbol; self.theme = theme }
    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.secondaryColor)
    }
}

/// Shown when a widget's load failed.
public struct WidgetMessage: View {
    let symbol: String, text: String, theme: WidgetTheme
    public init(symbol: String, text: String, theme: WidgetTheme) { self.symbol = symbol; self.text = text; self.theme = theme }
    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
            Text(text).font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center)
                .foregroundStyle(theme.secondaryColor).lineLimit(4).minimumScaleFactor(0.8)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
