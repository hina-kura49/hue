import SwiftUI
import Combine
import AppKit
import HueCore

/// One app as its own desktop item, like the icons macOS keeps on the desktop: click to open, drag it anywhere.
/// Its app, icon size and name come from the options (AppIconOptions), its size follows them
/// (WidgetInstance.customSize), and it always takes clicks.
public struct AppIconWidget: HueWidget {
    public static let kind = "app-icon"

    public init() {}
    public let id = AppIconWidget.kind
    public var name: String { L("App Icon") }
    public var summary: String { L("One app on its own: click to open, drag it anywhere on the desktop.") }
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

/// The icon with its name below, in white with a soft shadow like Finder's desktop labels.
struct AppIconView: View {
    let options: AppIconOptions
    @Environment(\.launcherActions) private var actions
    @Environment(\.launcherIcons) private var icons
    @Environment(\.displayScale) private var displayScale
    @Environment(\.widgetHover) private var hoverModel
    @State private var hovered = false

    var body: some View {
        let geo = AppIconGeometry(options)
        let name = options.app.isEmpty ? L("No app") : LauncherApps.name(options.app)
        Button { if !options.app.isEmpty { actions.open(options.app) } } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(16, geo.size.width * 0.2), style: .continuous)
                    .fill(.white.opacity(hovered ? 0.2 : 0))
                    .overlay(RoundedRectangle(cornerRadius: min(16, geo.size.width * 0.2), style: .continuous)
                        .strokeBorder(.white.opacity(hovered ? 0.35 : 0), lineWidth: 1))
                    .frame(width: geo.size.width - 2, height: geo.size.height - 2)
                    .offset(x: 1, y: 1)
                LauncherIcon(app: options.app, size: geo.icon.width, scale: max(2, displayScale), icons: icons, shadow: true)
                    .offset(x: geo.icon.minX, y: geo.icon.minY)
                if let label = geo.label {
                    Text(name)
                        .font(.system(size: geo.labelFontSize, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1).truncationMode(.middle)
                        .modifier(LegibleShadow(on: true))
                        .frame(width: label.width, height: label.height)
                        .offset(x: label.minX, y: label.minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LauncherPressStyle())
        .help(name)
        .accessibilityLabel(name)
        .modifier(AppIconMenu(app: options.app, actions: actions))
        .onReceive(hoverModel?.$point.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { hovered = $0 != nil }
    }
}

/// The right-click menu, only on the desktop: pictures (ImageRenderer) can't draw it.
private struct AppIconMenu: ViewModifier {
    let app: String
    let actions: LauncherActions

    func body(content: Content) -> some View {
        if let removeWidget = actions.removeWidget {
            content.contextMenu {
                Button(L("Open")) { actions.open(app) }.disabled(app.isEmpty)
                Button(L("Show in Finder")) { LauncherActions.reveal(app) }.disabled(app.isEmpty)
                Divider()
                Button(L("Remove from Desktop")) { removeWidget() }
            }
        } else {
            content
        }
    }
}
