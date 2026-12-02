import SwiftUI
import AppKit
import HueCore
import HueWidgets

// Liquid Glass look for Hue's own window: a translucent window, frosted cards, glass pills and a soft tint from the
// active theme. Everything falls back to solid system colors when Reduce Transparency is on, or when the user
// turns on Settings › Appearance › Solid window.

enum HueAppearance {
    /// UserDefaults key for Settings › Appearance › Solid window (no see-through window or cards).
    static let solidWindowKey = "solidWindow"
}

/// The window background: behind-window blur plus a faint gradient in the active theme's accent colors.
struct HueWindowBackground: View {
    let themeID: String
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(HueAppearance.solidWindowKey) private var solidWindow = false
    private var reduceTransparency: Bool { systemReduceTransparency || solidWindow }
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = WidgetTheme.named(themeID)
        ZStack {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                BehindWindowBlur(material: .fullScreenUI)
                LinearGradient(colors: [t.accent.swiftUI.opacity(scheme == .dark ? 0.16 : 0.12),
                                        t.accent2.swiftUI.opacity(scheme == .dark ? 0.10 : 0.08),
                                        Color.purple.opacity(scheme == .dark ? 0.10 : 0.06)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct BehindWindowBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.alphaValue = 0.72  // lets the wallpaper's color come through, like the reference glass
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// A frosted rounded surface with a thin light rim (cards, the inspector, sheets).
struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 18
    var highlighted = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(HueAppearance.solidWindowKey) private var solidWindow = false
    private var reduceTransparency: Bool { systemReduceTransparency || solidWindow }
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.10 : 0.35), .white.opacity(scheme == .dark ? 0.02 : 0.10)],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                }
            }
            .overlay {
                shape.strokeBorder(highlighted ? AnyShapeStyle(Color.accentColor)
                                   : AnyShapeStyle(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.35 : 0.85), .white.opacity(0.08),
                                                                           .white.opacity(scheme == .dark ? 0.18 : 0.4)],
                                                                  startPoint: .topLeading, endPoint: .bottomTrailing)),
                                   lineWidth: highlighted ? 2 : 1)
            }
            .shadow(color: .black.opacity(reduceTransparency ? 0 : (scheme == .dark ? 0.25 : 0.08)), radius: 10, y: 4)
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat = 18, highlighted: Bool = false) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, highlighted: highlighted))
    }
}

// MARK: - Buttons
//
// Three states must read differently at a glance, on any wallpaper, in light and dark mode and with Reduce
// Transparency on:
//   • enabled   – raised glass: solid-ish fill, visible rim and top highlight, soft shadow; brighter on hover,
//                 darker and slightly smaller while pressed; pointing-hand cursor.
//   • selected  – filled with the theme accent (darkened until white text passes 4.5:1) plus a checkmark.
//   • disabled  – flat: no fill, no shadow, dashed outline, ~38% text; no hover effect, arrow cursor.
// Primary actions use `.prominent`: accent fill without the checkmark.

/// The accent color of the active Hue theme (used to fill primary and selected buttons).
private struct HueAccentKey: EnvironmentKey { static let defaultValue = RGBA(hex: "#0a64d6") }
/// Set by `HueButton` when the action is unavailable: the button draws as disabled but still shows its tooltip
/// and, when clicked, explains why instead of doing nothing silently.
private struct HueInertKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var hueAccent: RGBA {
        get { self[HueAccentKey.self] }
        set { self[HueAccentKey.self] = newValue }
    }
    var hueInert: Bool {
        get { self[HueInertKey.self] }
        set { self[HueInertKey.self] = newValue }
    }
}

enum HueControl {
    /// Used when the theme accent is a gray (Mono, Metal): a gray primary button would look disabled.
    static let fallbackAccent = RGBA(hex: "#0a64d6")

    static func fill(_ accent: RGBA) -> Color { accent.accessibleFill(fallback: fallbackAccent).swiftUI }
}

struct GlassPillButtonStyle: ButtonStyle {
    enum Kind { case normal, selected, prominent }
    var kind: Kind = .normal

    func makeBody(configuration: Configuration) -> some View {
        GlassPillBody(configuration: configuration, kind: kind)
    }
}

private struct GlassPillBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: GlassPillButtonStyle.Kind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.hueInert) private var inert
    @Environment(\.hueAccent) private var accent
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @AppStorage(HueAppearance.solidWindowKey) private var solidWindow = false
    private var reduceTransparency: Bool { systemReduceTransparency || solidWindow }
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var enabled: Bool { isEnabled && !inert }
    private var filled: Bool { enabled && kind != .normal }
    private var pressed: Bool { enabled && configuration.isPressed }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        let shape = Capsule()
        HStack(spacing: 5) {
            if kind == .selected {
                Image(systemName: "checkmark").font(.caption2.weight(.heavy)).accessibilityHidden(true)
            }
            configuration.label
        }
        .font(.callout.weight(kind == .normal ? .medium : .semibold))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .foregroundStyle(foreground)
        .background { background(shape) }
        .overlay { border(shape) }
        .shadow(color: shadowColor, radius: filled ? 4 : 2, y: enabled ? 1 : 0)
        .scaleEffect(pressed ? 0.96 : 1)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .modifier(PointingHandCursor(active: enabled))
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        .accessibilityAddTraits(kind == .selected ? .isSelected : [])
        .accessibilityValue(enabled ? "" : L("Unavailable"))
    }

    private var foreground: Color {
        if !enabled { return Color.primary.opacity(0.38) }
        return filled ? .white : .primary
    }

    @ViewBuilder private func background(_ shape: Capsule) -> some View {
        if !enabled {
            Color.clear  // flat: nothing to press
        } else if filled {
            ZStack {
                shape.fill(HueControl.fill(accent))
                shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                if hovering { shape.fill(.white.opacity(0.12)) }
                if pressed { shape.fill(.black.opacity(0.18)) }
            }
        } else if reduceTransparency {
            ZStack {
                shape.fill(Color(nsColor: .controlColor))
                if hovering { shape.fill(Color.primary.opacity(0.07)) }
                if pressed { shape.fill(Color.primary.opacity(0.14)) }
            }
        } else {
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill(.white.opacity(dark ? (hovering ? 0.20 : 0.10) : (hovering ? 0.75 : 0.5)))
                if pressed { shape.fill(.black.opacity(dark ? 0.2 : 0.1)) }
            }
        }
    }

    @ViewBuilder private func border(_ shape: Capsule) -> some View {
        if !enabled {
            shape.strokeBorder(Color.primary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        } else if filled {
            shape.strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
        } else {
            ZStack {
                // A visible rim (darker in light mode), turning accent on hover, plus a light top highlight.
                shape.strokeBorder(hovering ? AnyShapeStyle(HueControl.fill(accent).opacity(0.9))
                                   : AnyShapeStyle(Color.primary.opacity(reduceTransparency ? 0.45 : (dark ? 0.35 : 0.22))),
                                   lineWidth: hovering ? 1.2 : 0.8)
                if !reduceTransparency {
                    shape.inset(by: 1).strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.35 : 0.9), .clear],
                                                                   startPoint: .top, endPoint: .center), lineWidth: 0.8)
                }
            }
        }
    }

    private var shadowColor: Color {
        guard enabled, !reduceTransparency else { return .clear }
        return filled ? HueControl.fill(accent).opacity(0.35) : .black.opacity(dark ? 0.35 : 0.12)
    }
}

/// Pointing hand over things you can press, arrow otherwise.
struct PointingHandCursor: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.pointerStyle(active ? .link : .default)
        } else {
            content.onHover { inside in (inside && active ? NSCursor.pointingHand : NSCursor.arrow).set() }
        }
    }
}

extension ButtonStyle where Self == GlassPillButtonStyle {
    static var glassPill: GlassPillButtonStyle { GlassPillButtonStyle() }
    static func glassPill(selected: Bool) -> GlassPillButtonStyle { GlassPillButtonStyle(kind: selected ? .selected : .normal) }
    static var glassProminent: GlassPillButtonStyle { GlassPillButtonStyle(kind: .prominent) }
}

/// A glass button that never fails silently. When `unavailable` holds a reason, the button draws as disabled,
/// its tooltip gives the reason, and clicking it shows the reason in a popover instead of doing nothing.
struct HueButton<Label: View>: View {
    var kind: GlassPillButtonStyle.Kind = .normal
    var unavailable: String?
    var help: String?
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var explaining = false

    var body: some View {
        Button {
            if unavailable == nil { action() } else { explaining = true }
        } label: { label() }
        .buttonStyle(GlassPillButtonStyle(kind: kind))
        .environment(\.hueInert, unavailable != nil)
        .help(unavailable ?? help ?? "")
        .accessibilityHint(unavailable ?? help ?? "")
        .popover(isPresented: $explaining, arrowEdge: .bottom) {
            SwiftUI.Label(unavailable ?? "", systemImage: "info.circle")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading).padding(12)
        }
    }
}

extension HueButton where Label == Text {
    init(_ title: String, kind: GlassPillButtonStyle.Kind = .normal, unavailable: String? = nil, help: String? = nil,
         action: @escaping () -> Void) {
        self.init(kind: kind, unavailable: unavailable, help: help, action: action) { Text(title) }
    }
}

extension RGBA {
    var swiftUI: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}
