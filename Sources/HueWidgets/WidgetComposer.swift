import SwiftUI
import AppKit
import CoreImage
import HueCore

/// Renders widgets onto a wallpaper picture for README images and previews. The live desktop uses the system
/// glass, which only exists on screen, so here Hue blurs the wallpaper behind each panel itself.
@MainActor
public enum WidgetComposer {
    public struct Item {
        public var instance: WidgetInstance
        /// Top-left corner in points.
        public var origin: CGPoint
        public init(instance: WidgetInstance, origin: CGPoint) { self.instance = instance; self.origin = origin }
    }

    static let ci = CIContext(options: [.workingColorSpace: Bitmap.colorSpace, .outputColorSpace: Bitmap.colorSpace])

    /// Blurred, slightly brightened crop of `wallpaper` (CG image in points * scale) under `rect` (points, top-left origin).
    static func frosted(_ wallpaper: CGImage, rect: CGRect, canvas: CGSize, radius: Double = 22) -> CGImage? {
        let sx = Double(wallpaper.width) / canvas.width, sy = Double(wallpaper.height) / canvas.height
        let input = CIImage(cgImage: wallpaper).clampedToExtent()
        let blurred = input.applyingGaussianBlur(sigma: radius * sx)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25, kCIInputBrightnessKey: 0.03])
        // CIImage has a bottom-left origin.
        let r = CGRect(x: rect.minX * sx, y: (canvas.height - rect.maxY) * sy, width: rect.width * sx, height: rect.height * sy)
        return ci.createCGImage(blurred, from: r)
    }

    /// Loads each item's value (sample data when the module has it, live data otherwise) and renders the scene.
    public static func render(wallpaper: CGImage, canvas: CGSize, items: [Item], manager: DesktopWidgetManager,
                              scale: CGFloat = 2, liveData: Bool = false) async -> CGImage? {
        var values: [UUID: (any Sendable)?] = [:]
        for item in items {
            guard let module = manager.registry.widget(item.instance.kind) else { continue }
            let ctx = manager.context(for: item.instance, sample: true)
            if !liveData, let s = module.sample(ctx) { values[item.instance.id] = s; continue }
            values[item.instance.id] = try? await module.load(ctx)
        }
        let scene = ZStack(alignment: .topLeading) {
            Image(decorative: wallpaper, scale: 1).resizable().frame(width: canvas.width, height: canvas.height)
            ForEach(items, id: \.instance.id) { item in
                if let module = manager.registry.widget(item.instance.kind) {
                    let size = item.instance.size.points()
                    let rect = CGRect(origin: item.origin, size: size)
                    let backdrop: WidgetBackdrop = frosted(wallpaper, rect: rect, canvas: canvas).map { .image($0) } ?? .live
                    WidgetPanel(module: module, context: manager.context(for: item.instance, sample: true),
                                value: values[item.instance.id] ?? nil)
                        .environment(\.widgetBackdrop, backdrop)
                        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                        .offset(x: item.origin.x, y: item.origin.y)
                }
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: scene)
        renderer.scale = scale
        return renderer.cgImage
    }

    /// A calm, neutral wallpaper (soft blue-violet-pink gradient with blurred light blobs), like the reference.
    public static func neutralWallpaper(size: CGSize, scale: CGFloat = 2) -> CGImage {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        var bmp = Bitmap(width: w, height: h)
        bmp.withContext { ctx in
            let cs = Bitmap.colorSpace
            let g = CGGradient(colorsSpace: cs, colors: [RGBA(hex: "#4d6a9a").cgColor, RGBA(hex: "#8a86b8").cgColor,
                                                          RGBA(hex: "#c9a9c6").cgColor, RGBA(hex: "#e6c3c9").cgColor] as CFArray,
                               locations: [0, 0.45, 0.8, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: CGFloat(w), y: 0), options: [])
            func blob(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: RGBA) {
                let rg = CGGradient(colorsSpace: cs, colors: [c.cgColor, c.withAlpha(0).cgColor] as CFArray, locations: [0, 1])!
                ctx.drawRadialGradient(rg, startCenter: CGPoint(x: x * CGFloat(w), y: y * CGFloat(h)), startRadius: 0,
                                       endCenter: CGPoint(x: x * CGFloat(w), y: y * CGFloat(h)), endRadius: r * CGFloat(w), options: [])
            }
            blob(0.18, 0.78, 0.32, RGBA(hex: "#6fb6d6").withAlpha(0.55))
            blob(0.78, 0.25, 0.36, RGBA(hex: "#f2a7b8").withAlpha(0.45))
            blob(0.55, 0.62, 0.28, RGBA(hex: "#b7a6ec").withAlpha(0.5))
            blob(0.92, 0.85, 0.22, RGBA(hex: "#ffd6a5").withAlpha(0.35))
        }
        return bmp.makeCGImage()
    }
}
