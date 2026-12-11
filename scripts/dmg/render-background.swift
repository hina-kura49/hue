// Renders an SVG to <prefix>.png (1x) and <prefix>@2x.png (2x) for a DMG window background.
//
//   swift scripts/dmg/render-background.swift Resources/dmg/background.svg Resources/dmg/background
//
// AppKit draws the SVG (fonts come from this Mac, so render on macOS with Hiragino Sans installed).
// The 2x file is marked 144 dpi so Finder and tiffutil treat it as the Retina version of the 1x file.
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let svg = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write("usage: render-background.swift <in.svg> <out-prefix>\n".data(using: .utf8)!)
    exit(1)
}
let size = svg.size
for (scale, suffix) in [(1, ""), (2, "@2x")] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                               pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size  // points, so the 2x file gets 144 dpi
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    svg.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    let out = URL(fileURLWithPath: args[2] + suffix + ".png")
    try rep.representation(using: .png, properties: [:])!.write(to: out)
    print(out.path, rep.pixelsWide, "x", rep.pixelsHigh)
}
