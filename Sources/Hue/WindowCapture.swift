import AppKit
import ScreenCaptureKit

/// Captures only the given Hue windows, composited by the window server (so live glass and blur are real),
/// cropped to `rect` (screen points). Other apps' windows are never included.
@MainActor
enum WindowCapture {
    static func capture(_ windows: [NSWindow], rect: NSRect) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ids = Set(windows.map { CGWindowID($0.windowNumber) })
            let scWindows = content.windows.filter { ids.contains($0.windowID) }
            guard let screen = windows.first?.screen ?? NSScreen.main,
                  let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == num.uint32Value }) else { return nil }
            let filter = SCContentFilter(display: display, including: scWindows)
            let cfg = SCStreamConfiguration()
            let scale = screen.backingScaleFactor
            // sourceRect is in display points with a top-left origin.
            let top = screen.frame.maxY - rect.maxY
            cfg.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: top, width: rect.width, height: rect.height)
            cfg.width = Int(rect.width * scale); cfg.height = Int(rect.height * scale)
            cfg.showsCursor = false
            cfg.capturesShadowsOnly = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        } catch {
            print("capture failed: \(error.localizedDescription)")
            return nil
        }
    }
}
