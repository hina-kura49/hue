import SwiftUI
import Combine
import AppKit
import HueCore

/// One app, file or folder as its own desktop item, like the icons Finder keeps on the desktop: click to open,
/// drag it anywhere. Its item, icon size and name come from the options (AppIconOptions), its size follows them
/// (WidgetInstance.customSize), and it always takes clicks.
public struct AppIconWidget: HueWidget {
    public static let kind = "app-icon"

    public init() {}
    public let id = AppIconWidget.kind
    public var name: String { L("App Icon") }
    public var summary: String { L("An app, file or folder on its own: click to open, drag it anywhere on the desktop.") }
    public let symbol = "app.dashed"
    public let sizes: [WidgetSize] = [.small]
    public let interactive = true

    public func showsPanel(_ ctx: WidgetContext) -> Bool { false }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 24 * 3600 }
    public func load(_ ctx: WidgetContext) async throws -> Int { 0 }
    public func sample(_ ctx: WidgetContext) -> Int? { 0 }

    /// The options of the instance (a common app in the gallery).
    public static func options(for ctx: WidgetContext) -> AppIconOptions {
        var o = AppIconOptions(ctx.instance.options)
        if o.app.isEmpty, ctx.isSample { o.app = LauncherApps.starterApps.first ?? "/System/Applications/Calendar.app" }
        return o
    }

    public func body(_ value: Int?, ctx: WidgetContext) -> some View {
        AppIconView(options: Self.options(for: ctx))
    }
}

/// The icon with its name below, in white with a soft shadow like Finder's desktop labels. A moved or deleted
/// item shows a dimmed placeholder and doesn't open.
struct AppIconView: View {
    let options: AppIconOptions
    @Environment(\.launcherActions) private var actions
    @Environment(\.launcherIcons) private var icons
    @Environment(\.displayScale) private var displayScale
    @Environment(\.widgetHover) private var hoverModel
    @State private var hovered = false

    var body: some View {
        let geo = AppIconGeometry(options)
        let kind = DesktopItem.kind(of: options.app)
        let available = kind != .none && kind != .missing
        let name = options.app.isEmpty ? L("No app") : DesktopItem.name(options.app)
        Button { if available { actions.open(options.app) } } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(16, geo.size.width * 0.2), style: .continuous)
                    .fill(.white.opacity(hovered ? 0.2 : 0))
                    .overlay(RoundedRectangle(cornerRadius: min(16, geo.size.width * 0.2), style: .continuous)
                        .strokeBorder(.white.opacity(hovered ? 0.35 : 0), lineWidth: 1))
                    .frame(width: geo.size.width - 2, height: geo.size.height - 2)
                    .offset(x: 1, y: 1)
                Group {
                    if available {
                        LauncherIcon(app: options.app, size: geo.icon.width, scale: max(2, displayScale), icons: icons, shadow: true)
                    } else {
                        MissingItemIcon(size: geo.icon.width)
                    }
                }
                .offset(x: geo.icon.minX, y: geo.icon.minY)
                if let label = geo.label {
                    Text(name)
                        .font(.system(size: geo.labelFontSize, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1).truncationMode(.middle)
                        .modifier(LegibleShadow(on: true))
                        .opacity(available || kind == .none ? 1 : 0.55)
                        .frame(width: label.width, height: label.height)
                        .offset(x: label.minX, y: label.minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LauncherPressStyle())
        .help(kind == .missing ? L("\(name) was moved or deleted") : name)
        .accessibilityLabel(name)
        .modifier(AppIconMenu(app: options.app, available: available, actions: actions))
        .onReceive(hoverModel?.$point.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { hovered = $0 != nil }
    }
}

/// The right-click menu, only on the desktop: pictures (ImageRenderer) can't draw it.
private struct AppIconMenu: ViewModifier {
    let app: String
    let available: Bool
    let actions: LauncherActions

    func body(content: Content) -> some View {
        if let removeWidget = actions.removeWidget {
            content.contextMenu {
                Button(L("Open")) { actions.open(app) }.disabled(!available)
                Button(L("Show in Finder")) { LauncherActions.reveal(app) }.disabled(!available)
                Divider()
                Button(L("Remove from Desktop")) { removeWidget() }
            }
        } else {
            content
        }
    }
}

/// Stands in for an item that was moved or deleted: a dimmed dashed outline with a question mark.
struct MissingItemIcon: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .strokeBorder(.white.opacity(0.6), style: StrokeStyle(lineWidth: max(1.5, size * 0.03), dash: [size * 0.08, size * 0.06]))
            .background(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(.white.opacity(0.08)))
            .overlay(Image(systemName: "questionmark").font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(.white.opacity(0.75)))
            .frame(width: size, height: size)
            .opacity(0.55)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1.5)
    }
}
