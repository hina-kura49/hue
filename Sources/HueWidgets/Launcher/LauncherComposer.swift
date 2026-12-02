import SwiftUI
import AppKit
import CoreImage
import HueCore

/// Renders launcher widgets and the Home overlay onto a wallpaper picture (previews and README images). The
/// live desktop uses the system glass, which only exists on screen, so here the wallpaper is blurred by Hue.
@MainActor
public enum LauncherComposer {
    public struct Item {
        public var set: LauncherSet
        public var look: LauncherLook
        /// Top-left corner in points.
        public var origin: CGPoint
        public init(set: LauncherSet, look: LauncherLook, origin: CGPoint) { self.set = set; self.look = look; self.origin = origin }
    }

    /// Launcher widgets on the wallpaper, optionally with the desktop filter layer under them.
    public static func renderDesktop(wallpaper: CGImage, canvas: CGSize, items: [Item], icons: LauncherIconSource,
                                     filter: DesktopFilter = DesktopFilter(), themeID: String = "clear", scale: CGFloat = 2) -> CGImage? {
        let theme = WidgetTheme.named(themeID)
        let px = (w: Int(canvas.width * scale), h: Int(canvas.height * scale))
        let base = filter.isActive
            ? DesktopFilterRenderer.render(wallpaper, width: px.w, height: px.h, filter: filter, tint: theme.accent) ?? wallpaper
            : DesktopFilterRenderer.render(wallpaper, width: px.w, height: px.h, filter: DesktopFilter(), tint: theme.accent) ?? wallpaper
        let scene = ZStack(alignment: .topLeading) {
            Image(decorative: base, scale: 1).resizable().frame(width: canvas.width, height: canvas.height)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let geo = LauncherGeometry(set: item.set, look: item.look)
                let ctx = context(for: item, theme: theme)
                let rect = CGRect(origin: item.origin, size: geo.size)
                WidgetPanel(module: AnyHueWidget(LauncherWidget()), context: ctx, value: 0)
                    .environment(\.widgetBackdrop, WidgetComposer.frosted(base, rect: rect, canvas: canvas).map { .image($0) } ?? .live)
                    .shadow(color: .black.opacity(item.look == .glass ? 0.18 : 0), radius: 18, y: 8)
                    .offset(x: item.origin.x, y: item.origin.y)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .environment(\.launcherIcons, icons)
        .environment(\.colorScheme, .dark)
        return render(scene, scale: scale)
    }

    /// The Home overlay over the wallpaper, with a dimmed app window behind it, the search showing `query`.
    public static func renderOverlay(wallpaper: CGImage, canvas: CGSize, sets: [LauncherSet], query: String,
                                     icons: LauncherIconSource, themeID: String = "clear", now: Date? = nil, scale: CGFloat = 2) -> CGImage? {
        let px = (w: Int(canvas.width * scale), h: Int(canvas.height * scale))
        let filled = DesktopFilterRenderer.render(wallpaper, width: px.w, height: px.h, filter: DesktopFilter(), tint: .white) ?? wallpaper
        // What the overlay covers: the desktop with an app window on it.
        let desk = ZStack(alignment: .topLeading) {
            Image(decorative: filled, scale: 1).resizable().frame(width: canvas.width, height: canvas.height)
            FakeWindow().frame(width: canvas.width * 0.56, height: canvas.height * 0.6)
                .offset(x: canvas.width * 0.22, y: canvas.height * 0.2)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        guard let behind = render(desk, scale: scale) else { return nil }
        let blurred = WidgetComposer.frosted(behind, rect: CGRect(origin: .zero, size: canvas), canvas: canvas, radius: 16) ?? behind
        let model = LauncherOverlayModel()
        model.query = query
        model.shown = true
        let view = LauncherOverlayView(model: model, sets: sets, theme: WidgetTheme.named(themeID), live: false, now: now)
            .environment(\.widgetBackdrop, .image(blurred))
            .environment(\.launcherIcons, icons)
            .frame(width: canvas.width, height: canvas.height)
        return render(view, scale: scale)
    }

    /// A widget context for a launcher that is not on the desktop.
    public static func context(for item: Item, theme: WidgetTheme) -> WidgetContext {
        var inst = WidgetInstance(kind: LauncherWidget.kind, size: .medium,
                                  options: [LauncherWidget.setKey: item.set.id.uuidString, LauncherLook.optionKey: item.look.rawValue])
        inst.customSize = LauncherGeometry(set: item.set, look: item.look).size
        return WidgetContext(instance: inst, theme: theme, fields: LauncherWidget().fields, launchers: [item.set])
    }

    static func render<V: View>(_ view: V, scale: CGFloat) -> CGImage? {
        let r = ImageRenderer(content: view)
        r.scale = scale
        return r.cgImage
    }
}

/// A plain app window for pictures: title bar with the three buttons and some text lines.
struct FakeWindow: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 12, height: 12)
                Spacer()
            }
            .padding(.horizontal, 14).frame(height: 38)
            .background(Color(white: 0.2))
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(0..<9, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.34)).frame(width: CGFloat(80 + (i * 37) % 70), height: 10)
                    }
                    Spacer()
                }
                .padding(18).frame(width: 200, alignment: .leading).background(Color(white: 0.16))
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.4)).frame(width: 260, height: 18)
                    ForEach(0..<12, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.3)).frame(width: CGFloat(320 + (i * 53) % 260), height: 10)
                    }
                    Spacer()
                }
                .padding(24).frame(maxWidth: .infinity, alignment: .leading).background(Color(white: 0.12))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 14)
    }
}
