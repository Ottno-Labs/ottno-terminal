import AppKit
import Testing

@testable import OttnoTerminal

@MainActor
private func opacity(of icon: UIIcon) throws -> [[CGFloat]] {
    let pixels = 48
    let rep = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    UIIcons.image(for: icon).draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return (0..<pixels).map { y in
        (0..<pixels).map { x in rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
    }
}

@MainActor
@Test func everyUIIconDrawsItsBundledFontAwesomeTemplateArtwork() throws {
    var drawings: [UIIcon: [[CGFloat]]] = [:]
    for icon in UIIcon.allCases {
        let image = UIIcons.image(for: icon)
        #expect(UIIcons.isBundled(icon), "\(icon)")
        #expect(image.isValid, "\(icon)")
        #expect(image.isTemplate, "\(icon)")
        #expect(image.size == NSSize(width: 24, height: 24), "\(icon)")
        #expect(image.accessibilityDescription == icon.accessibilityTitle)
        #expect(UIIcons.image(for: icon) === image)

        let alpha = try opacity(of: icon)
        drawings[icon] = alpha
        let covered = alpha.joined().filter { $0 > 0.5 }.count
        let coverage = Double(covered) / Double(48 * 48)
        #expect(coverage > 0.05 && coverage < 0.85, "\(icon) covers \(coverage)")
    }

    let icons = UIIcon.allCases
    for (index, icon) in icons.enumerated() {
        for other in icons[(index + 1)...] {
            let a = try #require(drawings[icon]).joined()
            let b = try #require(drawings[other]).joined()
            let differing = zip(a, b).filter { abs($0 - $1) > 0.5 }.count
            #expect(differing > 40, "\(icon) and \(other) differ in \(differing) pixels")
        }
    }
}
