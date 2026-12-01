import AppKit
import ScreenSaver
import SwiftUI
import os
import HueCore
import HueWidgets

private let log = Logger(subsystem: "io.github.hina-kura49.hue.saver", category: "saver")

/// Hue's screen saver: the user's desktop widgets (filtered by their lock screen setting) on a blurred backdrop.
/// Runs inside Apple's sandboxed `legacyScreenSaver` host, one instance per display. It reads only the files Hue
/// exported to `~/Library/Application Support/Hue/LockScreen`; it never uses the network or credentials.
@objc(HueSaverView)
final class HueSaverView: ScreenSaverView {
    private var model: SaverModel?
    private var host: NSView?
    private var stopObserver: NSObjectProtocol?

    override init?(frame: NSRect, isPreview: Bool) {
        // Bundle.main is Apple's screen saver host here; Hue's strings are inside Hue.saver.
        HueL10n.bundle = Bundle(for: HueSaverView.self)
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        // Pictures (photo widget, widget backgrounds) are looked up in the exported folder.
        setenv("HUE_SUPPORT_DIR", SaverExport.directoryForSaver.path, 1)
        // On macOS 14+ the host sometimes keeps savers alive after they are dismissed; stop the timer then.
        stopObserver = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screensaver.willstop"),
                                                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model?.stop() }
        }
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    deinit { if let stopObserver { DistributedNotificationCenter.default().removeObserver(stopObserver) } }

    private func build() {
        guard host == nil else { return }
        let model = SaverModel.fromExport()
        log.info("Hue saver: configured=\(model.configured, privacy: .public) items=\(model.layout.items.count, privacy: .public) preview=\(self.isPreview, privacy: .public) dir=\(SaverExport.directoryForSaver.path, privacy: .public)")
        self.model = model
        let key = window?.screen?.displayKey
        let root: AnyView
        if isPreview {
            // System Settings' thumbnail is small: lay out at a typical screen size and scale it down.
            let width = NSScreen.main?.frame.width ?? 1440
            root = AnyView(PreviewScaler(referenceWidth: width) { SaverSceneView(model: model, displayKey: key) })
        } else {
            root = AnyView(SaverSceneView(model: model, displayKey: key))
        }
        let h = NSHostingView(rootView: root)
        h.frame = bounds
        h.autoresizingMask = [.width, .height]
        h.safeAreaRegions = []
        addSubview(h)
        host = h
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { build() }
    }

    override func startAnimation() {
        super.startAnimation()
        build()
        model?.start()
    }

    override func stopAnimation() {
        super.stopAnimation()
        model?.stop()
    }

    override func animateOneFrame() {}
    override func draw(_ rect: NSRect) { NSColor.black.setFill(); rect.fill() }
    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}

/// Lays content out at a screen-like size (same aspect ratio as the thumbnail) and scales it down to fit.
private struct PreviewScaler<Content: View>: View {
    let referenceWidth: CGFloat
    @ViewBuilder let content: () -> Content
    var body: some View {
        GeometryReader { geo in
            let reference = CGSize(width: referenceWidth, height: referenceWidth * geo.size.height / max(1, geo.size.width))
            let k = geo.size.width / reference.width
            content()
                .frame(width: reference.width, height: reference.height)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(Color.black)
    }
}
