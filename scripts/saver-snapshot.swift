// Renders a .saver bundle offscreen to PNG, without touching the screen or the screen saver settings.
//
//   swiftc -O -o build/saver-snapshot scripts/saver-snapshot.swift
//   HUE_SAVER_DIR=/tmp/export build/saver-snapshot build/Hue.saver out.png [width height seconds preview]
//
// Loads the bundle like the screen saver host does (NSBundle + NSPrincipalClass), hosts the view in a window
// that is never ordered on screen, lets it animate, then draws the view hierarchy into a bitmap.
import AppKit
import ScreenSaver

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: saver-snapshot <bundle.saver> <out.png> [w h seconds preview]"); exit(2) }
let w = args.count > 3 ? Double(args[3]) ?? 1440 : 1440
let h = args.count > 4 ? Double(args[4]) ?? 900 : 900
let seconds = args.count > 5 ? Double(args[5]) ?? 3 : 3
let preview = args.count > 6 && args[6] == "preview"

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
guard let bundle = Bundle(path: args[1]), bundle.load(), let cls = bundle.principalClass as? ScreenSaverView.Type else {
    print("could not load \(args[1])"); exit(1)
}
let frame = NSRect(x: 0, y: 0, width: w, height: h)
guard let view = cls.init(frame: frame, isPreview: preview) else { print("init failed"); exit(1) }
let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = view
view.startAnimation()
RunLoop.main.run(until: Date().addingTimeInterval(seconds))
view.layoutSubtreeIfNeeded()
guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
view.cacheDisplay(in: view.bounds, to: rep)
view.stopAnimation()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2]) \(rep.pixelsWide)x\(rep.pixelsHigh)")
