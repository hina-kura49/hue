import SwiftUI
import AppKit
import HueCore

/// State of one screen saver view: the exported layout, decoded values and a one-second clock.
@MainActor
public final class SaverModel: ObservableObject {
    @Published public private(set) var now = Date()
    @Published private var live: [UUID: any Sendable] = [:]

    public let layout: SaverLayout
    /// False when Hue hasn't exported a layout yet (the saver then shows a big clock and a hint).
    public let configured: Bool
    let registry: WidgetRegistry
    let backdrop: CGImage
    private var snapshots: [UUID: any Sendable] = [:]
    private var timer: Timer?
    private var frostCache: [String: CGImage] = [:]
    private var canvasCache: (size: CGSize, image: CGImage)?
    private let startedAt = Date()

    public init(layout: SaverLayout?, backdrop: CGImage?, registry: WidgetRegistry = .builtIn) {
        self.registry = registry
        configured = layout != nil
        let fallback = SaverLayout(themeID: "clear", settings: SaverSettings(source: .clock),
                                   items: SaverExport.preset(.clock, from: [], registry: registry)
                                       .map { SaverItem(instance: $0, visibility: .show) })
        self.layout = layout ?? fallback
        self.backdrop = backdrop ?? WidgetComposer.neutralWallpaper(size: CGSize(width: 1440, height: 900), scale: 1)
        for item in self.layout.items where item.visibility == .show {
            if let data = item.value, let module = registry.widget(item.instance.kind), let v = module.decodeValue(data) {
                snapshots[item.instance.id] = v
            }
        }
    }

    /// Reads the files Hue exported (see `SaverExport`).
    public static func fromExport(dir: URL = SaverExport.directoryForSaver) -> SaverModel {
        let layout = SaverExport.read(from: dir)
        return SaverModel(layout: layout, backdrop: layout.flatMap { SaverExport.readBackdrop($0, from: dir) })
    }

    public func start() {
        guard timer == nil else { return }
        refreshLive()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.now = Date()
                if Int(self.now.timeIntervalSince(self.startedAt)) % 5 == 0 { self.refreshLive() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }

    /// Local, harmless data the saver reads itself (CPU and memory). The clock uses `now`.
    private func refreshLive() {
        for item in layout.items where item.visibility == .show && item.instance.kind == "system" {
            guard let module = registry.widget("system") else { continue }
            let ctx = context(for: item)
            let id = item.instance.id
            Task { @MainActor in
                if let v = try? await module.load(ctx) { self.live[id] = v }
            }
        }
    }

    func context(for item: SaverItem) -> WidgetContext {
        WidgetContext(instance: item.instance, theme: WidgetTheme.named(item.instance.themeOverride ?? layout.themeID),
                      fields: registry.widget(item.instance.kind)?.fields ?? [], commands: layout.commands)
    }

    func value(for item: SaverItem) -> (any Sendable)? {
        if item.instance.kind == "clock" { return now }
        return live[item.instance.id] ?? snapshots[item.instance.id]
    }

    /// Top-left corners of the items on a canvas (before drift).
    func origins(canvas: CGSize, displayKey: String?) -> [CGPoint] {
        let sizes = layout.items.map { $0.instance.size.points() }
        let centered = SaverArrangement.centered(sizes, in: canvas)
        guard layout.settings.arrangement == .desktop, layout.settings.source == .desktop else { return centered }
        return layout.items.enumerated().map { i, item in
            let placements = item.instance.placements
            guard let p = displayKey.flatMap({ placements[$0] }) ?? item.instance.display.flatMap({ placements[$0] }) ?? placements.values.first
            else { return centered[i] }
            // Desktop positions are measured from the visible frame (below the menu bar); keep them on screen.
            let s = WidgetLayout.snap(WidgetPlacement(x: p.x, y: p.y + 30), size: sizes[i], grid: 1, in: canvas)
            return CGPoint(x: s.x, y: s.y)
        }
    }

    /// The backdrop filled to `size` (points, one pixel per point; it is blurred anyway).
    func canvasImage(_ size: CGSize) -> CGImage {
        if let c = canvasCache, c.size == size { return c.image }
        let w = max(1, Int(size.width)), h = max(1, Int(size.height))
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            let iw = Double(backdrop.width), ih = Double(backdrop.height)
            let k = max(Double(w) / iw, Double(h) / ih)
            let dw = iw * k, dh = ih * k
            ctx.interpolationQuality = .high
            ctx.draw(backdrop, in: CGRect(x: (Double(w) - dw) / 2, y: (Double(h) - dh) / 2, width: dw, height: dh))
        }
        let img = bmp.makeCGImage()
        canvasCache = (size, img)
        frostCache = [:]
        return img
    }

    func frosted(_ id: UUID, rect: CGRect, canvas: CGSize) -> CGImage? {
        let key = "\(id)-\(Int(rect.minX))-\(Int(rect.minY))-\(Int(canvas.width))"
        if let f = frostCache[key] { return f }
        let f = WidgetComposer.frosted(canvasImage(canvas), rect: rect, canvas: canvas, radius: 18)
        frostCache[key] = f
        return f
    }
}

/// The whole saver for one display: blurred backdrop, glass widgets, slow drift.
public struct SaverSceneView: View {
    @ObservedObject var model: SaverModel
    let displayKey: String?
    static let margin: CGFloat = 48

    public init(model: SaverModel, displayKey: String?) { self.model = model; self.displayKey = displayKey }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let m = Self.margin
            let canvas = CGSize(width: size.width + 2 * m, height: size.height + 2 * m)
            let bg = model.canvasImage(canvas)
            let d = SaverArrangement.drift(at: model.now.timeIntervalSinceReferenceDate)
            let origins = model.origins(canvas: size, displayKey: displayKey)
            ZStack(alignment: .topLeading) {
                Image(decorative: bg, scale: 1).resizable().frame(width: canvas.width, height: canvas.height)
                    .offset(x: -m + d.width, y: -m + d.height)
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
                ForEach(Array(model.layout.items.enumerated()), id: \.element.instance.id) { i, item in
                    let s = item.instance.size.points()
                    let o = origins[i]
                    let crop = model.frosted(item.instance.id, rect: CGRect(x: o.x + m, y: o.y + m, width: s.width, height: s.height), canvas: canvas)
                    panel(item)
                        .environment(\.widgetBackdrop, crop.map { .image($0) } ?? .live)
                        .shadow(color: .black.opacity(0.22), radius: 20, y: 10)
                        .offset(x: o.x + d.width, y: o.y + d.height)
                }
                if !model.configured {
                    Text(L("Set up the lock screen in Hue › Desktop Widgets › Lock Screen."))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                        .frame(width: size.width).offset(y: size.height - 60 + d.height)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
        .environment(\.colorScheme, .dark)
        .background(Color.black)
    }

    @ViewBuilder func panel(_ item: SaverItem) -> some View {
        let ctx = model.context(for: item)
        if item.visibility == .redacted, let r = item.redacted {
            GlassPanel(theme: ctx.theme) {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(r.title, symbol: r.symbol, theme: ctx.theme)
                    Spacer(minLength: 0)
                    Image(systemName: "lock.fill").font(.system(size: 18, weight: .medium)).foregroundStyle(ctx.theme.secondaryColor)
                    Text(r.text).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .frame(width: item.instance.size.points().width, height: item.instance.size.points().height)
        } else if let module = model.registry.widget(item.instance.kind) {
            WidgetPanel(module: module, context: ctx, value: model.value(for: item))
        }
    }
}
