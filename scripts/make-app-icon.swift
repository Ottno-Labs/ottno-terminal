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

let topColor = NSColor(red: 0.102, green: 0.114, blue: 0.141, alpha: 1)
let bottomColor = NSColor(red: 0.043, green: 0.051, blue: 0.067, alpha: 1)
let cursorTopColor = NSColor(red: 0.04, green: 0.518, blue: 1.0, alpha: 1)
let cursorBottomColor = NSColor(red: 0.0, green: 0.45, blue: 0.95, alpha: 1)
let cursorGlowColor = NSColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1)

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

    let tileRect = NSRect(x: 80, y: 80, width: 864, height: 864)
    let tile = NSBezierPath(roundedRect: tileRect, xRadius: 188, yRadius: 188)

    NSGraphicsContext.saveGraphicsState()
    let outerShadow = NSShadow()
    outerShadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
    outerShadow.shadowOffset = NSSize(width: 0, height: -18 * unit)
    outerShadow.shadowBlurRadius = 28 * unit
    outerShadow.set()
    bottomColor.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    tile.addClip()

    if let bgGradient = NSGradient(starting: bottomColor, ending: topColor) {
        bgGradient.draw(in: tileRect, angle: 90)
    }

    if let sheen = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.06),
        NSColor.white.withAlphaComponent(0.0),
    ]) {
        sheen.draw(
            fromCenter: NSPoint(x: 512, y: 860), radius: 0,
            toCenter: NSPoint(x: 512, y: 560), radius: 520, options: [])
    }

    let rim = NSBezierPath(
        roundedRect: tileRect.insetBy(dx: 1.5, dy: 1.5), xRadius: 186.5, yRadius: 186.5)
    rim.lineWidth = max(1 / unit, 3)
    NSColor.white.withAlphaComponent(0.117).setStroke()
    rim.stroke()

    // The mark and baseline cursor form one prompt; snap the cursor to whole pixels.
    let scale = 492 / max(image.size.width, image.size.height)
    let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
    let markRect = NSRect(
        x: 186, y: 512 - size.height / 2,
        width: size.width, height: size.height)

    NSGraphicsContext.saveGraphicsState()
    let markShadow = NSShadow()
    markShadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    markShadow.shadowOffset = NSSize(width: 0, height: -6 * unit)
    markShadow.shadowBlurRadius = 14 * unit
    markShadow.set()
    image.draw(in: markRect)
    NSGraphicsContext.restoreGraphicsState()

    func snapped(_ value: CGFloat) -> CGFloat { (value * unit).rounded() / unit }
    let cursorRect = NSRect(
        x: snapped(706), y: snapped(290), width: snapped(128),
        height: max(1 / unit, snapped(46)))
    let cursorPath = NSBezierPath(roundedRect: cursorRect, xRadius: 9, yRadius: 9)

    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = cursorGlowColor.withAlphaComponent(0.55)
    glow.shadowOffset = .zero
    glow.shadowBlurRadius = 24 * unit
    glow.set()
    cursorTopColor.setFill()
    cursorPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    if let cursorGradient = NSGradient(starting: cursorBottomColor, ending: cursorTopColor) {
        cursorGradient.draw(in: cursorPath, angle: 90)
    }

    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fputs("Unable to encode icon image: \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: output.appendingPathComponent(name), options: .atomic)
}
