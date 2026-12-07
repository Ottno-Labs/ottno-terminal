import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: make-app-icon.swift <brand.svg> <output.iconset>\n", stderr)
    exit(1)
}

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
guard let image = NSImage(contentsOf: source), image.isValid,
    image.size.width > 0, image.size.height > 0
else {
    fputs("Unable to read brand image: \(source.path)\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let icons: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

for (name, pixels) in icons {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else {
        fputs("Unable to create icon image: \(name)\n", stderr)
        exit(1)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let unit = CGFloat(pixels) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: unit)
    transform.concat()

    let tile = NSBezierPath(
        roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864),
        xRadius: 188, yRadius: 188)
    NSColor(white: 0.065, alpha: 1).setFill()
    tile.fill()

    // The mark and baseline cursor form one prompt; snap the cursor to whole pixels.
    let scale = 492 / max(image.size.width, image.size.height)
    let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
    image.draw(
        in: NSRect(
            x: 188, y: 512 - size.height / 2,
            width: size.width, height: size.height))
    func snapped(_ value: CGFloat) -> CGFloat { (value * unit).rounded() / unit }
    NSColor.white.setFill()
    NSBezierPath(
        roundedRect: NSRect(
            x: snapped(706), y: snapped(290), width: snapped(128),
            height: max(1 / unit, snapped(48))),
        xRadius: 8, yRadius: 8
    ).fill()
    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fputs("Unable to encode icon image: \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: output.appendingPathComponent(name), options: .atomic)
}
