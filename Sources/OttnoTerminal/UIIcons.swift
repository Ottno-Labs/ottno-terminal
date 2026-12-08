import AppKit
import SwiftUI

// The interface icons below come from Font Awesome Free 6.7.2
// (@fortawesome/free-solid-svg-icons, https://fontawesome.com), Copyright 2024 Fonticons, Inc.,
// licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/); see
// ThirdPartyLicenses/fontawesome-free-LICENSE.txt and THIRD_PARTY_NOTICES.md. Each path has
// space-separated arc parameters and is centered in a square viewBox so AppKit draws every glyph
// at a uniform scale as a monochrome template image.

enum UIIcon: String, CaseIterable, Equatable, Sendable {
    case sliders
    case palette
    case keyboard
    case bell
    case bellSlash
    case universalAccess
    case tableColumns
    case terminal
    case iCursor
    case shieldHalved
    case volumeHigh
    case volumeXmark
    case play
    case stop
    case bolt
    case circleCheck
    case waveSquare
    case folderOpen
    case plus
    case gear

    var accessibilityTitle: String {
        switch self {
        case .sliders: "General settings"
        case .palette: "Appearance"
        case .keyboard: "Keyboard"
        case .bell: "Notifications"
        case .bellSlash: "Muted notifications"
        case .universalAccess: "Accessibility"
        case .tableColumns: "Navigator"
        case .terminal: "Terminal"
        case .iCursor: "Cursor style"
        case .shieldHalved: "Security and privacy"
        case .volumeHigh: "Sound effects enabled"
        case .volumeXmark: "Sound effects muted"
        case .play: "Preview sound"
        case .stop: "Stop preview"
        case .bolt: "Urgent attention"
        case .circleCheck: "Completions"
        case .waveSquare: "Activity cues"
        case .folderOpen: "Folder"
        case .plus: "New pane"
        case .gear: "Settings"
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .sliders: "slider.horizontal.3"
        case .palette: "paintpalette"
        case .keyboard: "keyboard"
        case .bell: "bell"
        case .bellSlash: "bell.slash"
        case .universalAccess: "accessibility"
        case .tableColumns: "sidebar.left"
        case .terminal: "terminal"
        case .iCursor: "character.cursor.ibeam"
        case .shieldHalved: "lock.shield"
        case .volumeHigh: "speaker.wave.2"
        case .volumeXmark: "speaker.slash"
        case .play: "play.fill"
        case .stop: "stop.fill"
        case .bolt: "bolt.fill"
        case .circleCheck: "checkmark.circle.fill"
        case .waveSquare: "waveform.path.ecg"
        case .folderOpen: "folder"
        case .plus: "plus"
        case .gear: "gearshape"
        }
    }
}

@MainActor
enum UIIcons {
    static let size = NSSize(width: 24, height: 24)
    private static var cache: [UIIcon: (image: NSImage, isBundled: Bool)] = [:]

    static func image(for icon: UIIcon) -> NSImage {
        entry(for: icon).image
    }

    static func isBundled(_ icon: UIIcon) -> Bool {
        entry(for: icon).isBundled
    }

    private static func entry(for icon: UIIcon) -> (image: NSImage, isBundled: Bool) {
        if let entry = cache[icon] { return entry }
        let drawn = artwork(for: icon)
        let entry = (image: drawn ?? fallback(for: icon), isBundled: drawn != nil)
        cache[icon] = entry
        return entry
    }

    private static func artwork(for icon: UIIcon) -> NSImage? {
        let spec = specification(for: icon)
        let box = max(spec.width, spec.height)
        let minX = -(box - spec.width) / 2
        let minY = -(box - spec.height) / 2
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" \
            viewBox="\(minX) \(minY) \(box) \(box)">\
            <path d="\(spec.path)"/></svg>
            """
        guard let image = NSImage(data: Data(svg.utf8)), image.isValid, image.size == size
        else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = icon.accessibilityTitle
        return image
    }

    private static func fallback(for icon: UIIcon) -> NSImage {
        let image =
            NSImage(
                systemSymbolName: icon.fallbackSymbol,
                accessibilityDescription: icon.accessibilityTitle)
            ?? NSImage(size: size)
        image.isTemplate = true
        return image
    }

    private struct Specification {
        var width: Int
        var height: Int
        var path: String
    }

    private static func specification(for icon: UIIcon) -> Specification {
        switch icon {
        case .sliders: Specification(width: 512, height: 512, path: slidersPath)
        case .palette: Specification(width: 512, height: 512, path: palettePath)
        case .keyboard: Specification(width: 576, height: 512, path: keyboardPath)
        case .bell: Specification(width: 448, height: 512, path: bellPath)
        case .bellSlash: Specification(width: 640, height: 512, path: bellSlashPath)
        case .universalAccess: Specification(width: 512, height: 512, path: universalAccessPath)
        case .tableColumns: Specification(width: 512, height: 512, path: tableColumnsPath)
        case .terminal: Specification(width: 576, height: 512, path: terminalPath)
        case .iCursor: Specification(width: 256, height: 512, path: iCursorPath)
        case .shieldHalved: Specification(width: 512, height: 512, path: shieldHalvedPath)
        case .volumeHigh: Specification(width: 640, height: 512, path: volumeHighPath)
        case .volumeXmark: Specification(width: 576, height: 512, path: volumeXmarkPath)
        case .play: Specification(width: 384, height: 512, path: playPath)
        case .stop: Specification(width: 384, height: 512, path: stopPath)
        case .bolt: Specification(width: 448, height: 512, path: boltPath)
        case .circleCheck: Specification(width: 512, height: 512, path: circleCheckPath)
        case .waveSquare: Specification(width: 640, height: 512, path: waveSquarePath)
        case .folderOpen: Specification(width: 576, height: 512, path: folderOpenPath)
        case .plus: Specification(width: 448, height: 512, path: plusPath)
        case .gear: Specification(width: 512, height: 512, path: gearPath)
        }
    }

    /// Font Awesome Free Solid `fa-sliders` (512 x 512)
    private static let slidersPath = [
        "M0 416c0 17.7 14.3 32 32 32l54.7 0c12.3 28.3 40.5 48 73.3 48s61 -19.7 73.3 -48L480",
        "448c17.7 0 32 -14.3 32 -32s-14.3 -32 -32 -32l-246.7 0c-12.3 -28.3 -40.5 -48 -73.3",
        "-48s-61 19.7 -73.3 48L32 384c-17.7 0 -32 14.3 -32 32zm128 0a32 32 0 1 1 64 0 32 32 0",
        "1 1 -64 0zM320 256a32 32 0 1 1 64 0 32 32 0 1 1 -64 0zm32 -80c-32.8 0 -61 19.7 -73.3",
        "48L32 224c-17.7 0 -32 14.3 -32 32s14.3 32 32 32l246.7 0c12.3 28.3 40.5 48 73.3 48s61",
        "-19.7 73.3 -48l54.7 0c17.7 0 32 -14.3 32 -32s-14.3 -32 -32 -32l-54.7 0c-12.3 -28.3",
        "-40.5 -48 -73.3 -48zM192 128a32 32 0 1 1 0 -64 32 32 0 1 1 0 64zm73.3 -64C253 35.7",
        "224.8 16 192 16s-61 19.7 -73.3 48L32 64C14.3 64 0 78.3 0 96s14.3 32 32 32l86.7",
        "0c12.3 28.3 40.5 48 73.3 48s61 -19.7 73.3 -48L480 128c17.7 0 32 -14.3 32 -32s-14.3",
        "-32 -32 -32L265.3 64z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-palette` (512 x 512)
    private static let palettePath = [
        "M512 256c0 .9 0 1.8 0 2.7c-.4 36.5 -33.6 61.3 -70.1 61.3L344 320c-26.5 0 -48 21.5",
        "-48 48c0 3.4 .4 6.7 1 9.9c2.1 10.2 6.5 20 10.8 29.9c6.1 13.8 12.1 27.5 12.1 42c0",
        "31.8 -21.6 60.7 -53.4 62c-3.5 .1 -7 .2 -10.6 .2C114.6 512 0 397.4 0 256S114.6 0 256",
        "0S512 114.6 512 256zM128 288a32 32 0 1 0 -64 0 32 32 0 1 0 64 0zm0 -96a32 32 0 1 0 0",
        "-64 32 32 0 1 0 0 64zM288 96a32 32 0 1 0 -64 0 32 32 0 1 0 64 0zm96 96a32 32 0 1 0 0",
        "-64 32 32 0 1 0 0 64z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-keyboard` (576 x 512)
    private static let keyboardPath = [
        "M64 64C28.7 64 0 92.7 0 128L0 384c0 35.3 28.7 64 64 64l448 0c35.3 0 64 -28.7 64",
        "-64l0 -256c0 -35.3 -28.7 -64 -64 -64L64 64zm16 64l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8",
        "-7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32c0 -8.8 7.2 -16 16 -16zM64 240c0",
        "-8.8 7.2 -16 16 -16l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0",
        "-16 -7.2 -16 -16l0 -32zm16 80l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32",
        "0c-8.8 0 -16 -7.2 -16 -16l0 -32c0 -8.8 7.2 -16 16 -16zm80 -176c0 -8.8 7.2 -16 16",
        "-16l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16",
        "-16l0 -32zm16 80l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16",
        "-7.2 -16 -16l0 -32c0 -8.8 7.2 -16 16 -16zM160 336c0 -8.8 7.2 -16 16 -16l224 0c8.8 0",
        "16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-224 0c-8.8 0 -16 -7.2 -16 -16l0 -32zM272",
        "128l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16",
        "-16l0 -32c0 -8.8 7.2 -16 16 -16zM256 240c0 -8.8 7.2 -16 16 -16l32 0c8.8 0 16 7.2 16",
        "16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32zM368 128l32 0c8.8 0",
        "16 7.2 16 16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32c0 -8.8",
        "7.2 -16 16 -16zM352 240c0 -8.8 7.2 -16 16 -16l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8",
        "-7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32zM464 128l32 0c8.8 0 16 7.2 16",
        "16l0 32c0 8.8 -7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32c0 -8.8 7.2 -16 16",
        "-16zM448 240c0 -8.8 7.2 -16 16 -16l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8 -7.2 16 -16",
        "16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32zm16 80l32 0c8.8 0 16 7.2 16 16l0 32c0 8.8",
        "-7.2 16 -16 16l-32 0c-8.8 0 -16 -7.2 -16 -16l0 -32c0 -8.8 7.2 -16 16 -16z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-bell` (448 x 512)
    private static let bellPath = [
        "M224 0c-17.7 0 -32 14.3 -32 32l0 19.2C119 66 64 130.6 64 208l0 18.8c0 47 -17.3 92.4",
        "-48.5 127.6l-7.4 8.3c-8.4 9.4 -10.4 22.9 -5.3 34.4S19.4 416 32 416l384 0c12.6 0 24",
        "-7.4 29.2 -18.9s3.1 -25 -5.3 -34.4l-7.4 -8.3C401.3 319.2 384 273.9 384 226.8l0",
        "-18.8c0 -77.4 -55 -142 -128 -156.8L256 32c0 -17.7 -14.3 -32 -32 -32zm45.3 493.3c12",
        "-12 18.7 -28.3 18.7 -45.3l-64 0 -64 0c0 17 6.7 33.3 18.7 45.3s28.3 18.7 45.3",
        "18.7s33.3 -6.7 45.3 -18.7z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-bell-slash` (640 x 512)
    private static let bellSlashPath = [
        "M38.8 5.1C28.4 -3.1 13.3 -1.2 5.1 9.2S-1.2 34.7 9.2 42.9l592 464c10.4 8.2 25.5 6.3",
        "33.7 -4.1s6.3 -25.5 -4.1 -33.7l-90.2 -70.7c.2 -.4 .4 -.9 .6 -1.3c5.2 -11.5 3.1 -25",
        "-5.3 -34.4l-7.4 -8.3C497.3 319.2 480 273.9 480 226.8l0 -18.8c0 -77.4 -55 -142 -128",
        "-156.8L352 32c0 -17.7 -14.3 -32 -32 -32s-32 14.3 -32 32l0 19.2c-42.6 8.6 -79 34.2",
        "-102 69.3L38.8 5.1zM406.2 416L160 222.1l0 4.8c0 47 -17.3 92.4 -48.5 127.6l-7.4",
        "8.3c-8.4 9.4 -10.4 22.9 -5.3 34.4S115.4 416 128 416l278.2 0zm-40.9 77.3c12 -12 18.7",
        "-28.3 18.7 -45.3l-64 0 -64 0c0 17 6.7 33.3 18.7 45.3s28.3 18.7 45.3 18.7s33.3 -6.7",
        "45.3 -18.7z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-universal-access` (512 x 512)
    private static let universalAccessPath = [
        "M0 256a256 256 0 1 1 512 0A256 256 0 1 1 0 256zm161.5 -86.1c-12.2 -5.2 -26.3 .4",
        "-31.5 12.6s.4 26.3 12.6 31.5l11.9 5.1c17.3 7.4 35.2 12.9 53.6 16.3l0 50.1c0 4.3 -.7",
        "8.6 -2.1 12.6l-28.7 86.1c-4.2 12.6 2.6 26.2 15.2 30.4s26.2 -2.6 30.4 -15.2l24.4",
        "-73.2c1.3 -3.8 4.8 -6.4 8.8 -6.4s7.6 2.6 8.8 6.4l24.4 73.2c4.2 12.6 17.8 19.4 30.4",
        "15.2s19.4 -17.8 15.2 -30.4l-28.7 -86.1c-1.4 -4.1 -2.1 -8.3 -2.1 -12.6l0 -50.1c18.4",
        "-3.5 36.3 -8.9 53.6 -16.3l11.9 -5.1c12.2 -5.2 17.8 -19.3 12.6 -31.5s-19.3 -17.8",
        "-31.5 -12.6L338.7 175c-26.1 11.2 -54.2 17 -82.7 17s-56.5 -5.8 -82.7 -17l-11.9",
        "-5.1zM256 160a40 40 0 1 0 0 -80 40 40 0 1 0 0 80z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-table-columns` (512 x 512)
    private static let tableColumnsPath = [
        "M0 96C0 60.7 28.7 32 64 32l384 0c35.3 0 64 28.7 64 64l0 320c0 35.3 -28.7 64 -64",
        "64L64 480c-35.3 0 -64 -28.7 -64 -64L0 96zm64 64l0 256 160 0 0 -256L64 160zm384",
        "0l-160 0 0 256 160 0 0 -256z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-terminal` (576 x 512)
    private static let terminalPath = [
        "M9.4 86.6C-3.1 74.1 -3.1 53.9 9.4 41.4s32.8 -12.5 45.3 0l192 192c12.5 12.5 12.5 32.8",
        "0 45.3l-192 192c-12.5 12.5 -32.8 12.5 -45.3 0s-12.5 -32.8 0 -45.3L178.7 256 9.4",
        "86.6zM256 416l288 0c17.7 0 32 14.3 32 32s-14.3 32 -32 32l-288 0c-17.7 0 -32 -14.3",
        "-32 -32s14.3 -32 32 -32z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-i-cursor` (256 x 512)
    private static let iCursorPath = [
        "M.1 29.3C-1.4 47 11.7 62.4 29.3 63.9l8 .7C70.5 67.3 96 95 96 128.3L96 224l-32",
        "0c-17.7 0 -32 14.3 -32 32s14.3 32 32 32l32 0 0 95.7c0 33.3 -25.5 61 -58.7 63.8l-8",
        ".7C11.7 449.6 -1.4 465 .1 482.7s16.9 30.7 34.5 29.2l8 -.7c34.1 -2.8 64.2 -18.9 85.4",
        "-42.9c21.2 24 51.2 40 85.4 42.9l8 .7c17.6 1.5 33.1 -11.6 34.5 -29.2s-11.6 -33.1",
        "-29.2 -34.5l-8 -.7C185.5 444.7 160 417 160 383.7l0 -95.7 32 0c17.7 0 32 -14.3 32",
        "-32s-14.3 -32 -32 -32l-32 0 0 -95.7c0 -33.3 25.5 -61 58.7 -63.8l8 -.7c17.6 -1.5 30.7",
        "-16.9 29.2 -34.5S239 -1.4 221.3 .1l-8 .7C179.2 3.6 149.2 19.7 128 43.7c-21.2 -24",
        "-51.2 -40 -85.4 -42.9l-8 -.7C17 -1.4 1.6 11.7 .1 29.3z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-shield-halved` (512 x 512)
    private static let shieldHalvedPath = [
        "M256 0c4.6 0 9.2 1 13.4 2.9L457.7 82.8c22 9.3 38.4 31 38.3 57.2c-.5 99.2 -41.3 280.7",
        "-213.6 363.2c-16.7 8 -36.1 8 -52.8 0C57.3 420.7 16.5 239.2 16 140c-.1 -26.2 16.3",
        "-47.9 38.3 -57.2L242.7 2.9C246.8 1 251.4 0 256 0zm0 66.8l0 378.1C394 378 431.1 230.1",
        "432 141.4L256 66.8s0 0 0 0z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-volume-high` (640 x 512)
    private static let volumeHighPath = [
        "M533.6 32.5C598.5 85.2 640 165.8 640 256s-41.5 170.7 -106.4 223.5c-10.3 8.4 -25.4",
        "6.8 -33.8 -3.5s-6.8 -25.4 3.5 -33.8C557.5 398.2 592 331.2 592 256s-34.5 -142.2 -88.7",
        "-186.3c-10.3 -8.4 -11.8 -23.5 -3.5 -33.8s23.5 -11.8 33.8 -3.5zM473.1 107c43.2 35.2",
        "70.9 88.9 70.9 149s-27.7 113.8 -70.9 149c-10.3 8.4 -25.4 6.8 -33.8 -3.5s-6.8 -25.4",
        "3.5 -33.8C475.3 341.3 496 301.1 496 256s-20.7 -85.3 -53.2 -111.8c-10.3 -8.4 -11.8",
        "-23.5 -3.5 -33.8s23.5 -11.8 33.8 -3.5zm-60.5 74.5C434.1 199.1 448 225.9 448",
        "256s-13.9 56.9 -35.4 74.5c-10.3 8.4 -25.4 6.8 -33.8 -3.5s-6.8 -25.4 3.5 -33.8C393.1",
        "284.4 400 271 400 256s-6.9 -28.4 -17.7 -37.3c-10.3 -8.4 -11.8 -23.5 -3.5 -33.8s23.5",
        "-11.8 33.8 -3.5zM301.1 34.8C312.6 40 320 51.4 320 64l0 384c0 12.6 -7.4 24 -18.9",
        "29.2s-25 3.1 -34.4 -5.3L131.8 352 64 352c-35.3 0 -64 -28.7 -64 -64l0 -64c0 -35.3",
        "28.7 -64 64 -64l67.8 0L266.7 40.1c9.4 -8.4 22.9 -10.4 34.4 -5.3z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-volume-xmark` (576 x 512)
    private static let volumeXmarkPath = [
        "M301.1 34.8C312.6 40 320 51.4 320 64l0 384c0 12.6 -7.4 24 -18.9 29.2s-25 3.1 -34.4",
        "-5.3L131.8 352 64 352c-35.3 0 -64 -28.7 -64 -64l0 -64c0 -35.3 28.7 -64 64 -64l67.8",
        "0L266.7 40.1c9.4 -8.4 22.9 -10.4 34.4 -5.3zM425 167l55 55 55 -55c9.4 -9.4 24.6 -9.4",
        "33.9 0s9.4 24.6 0 33.9l-55 55 55 55c9.4 9.4 9.4 24.6 0 33.9s-24.6 9.4 -33.9 0l-55",
        "-55 -55 55c-9.4 9.4 -24.6 9.4 -33.9 0s-9.4 -24.6 0 -33.9l55 -55 -55 -55c-9.4 -9.4",
        "-9.4 -24.6 0 -33.9s24.6 -9.4 33.9 0z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-play` (384 x 512)
    private static let playPath = [
        "M73 39c-14.8 -9.1 -33.4 -9.4 -48.5 -.9S0 62.6 0 80L0 432c0 17.4 9.4 33.4 24.5",
        "41.9s33.7 8.1 48.5 -.9L361 297c14.3 -8.7 23 -24.2 23 -41s-8.7 -32.2 -23 -41L73 39z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-stop` (384 x 512)
    private static let stopPath = [
        "M0 128C0 92.7 28.7 64 64 64H320c35.3 0 64 28.7 64 64V384c0 35.3 -28.7 64 -64",
        "64H64c-35.3 0 -64 -28.7 -64 -64V128z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-bolt` (448 x 512)
    private static let boltPath = [
        "M349.4 44.6c5.9 -13.7 1.5 -29.7 -10.6 -38.5s-28.6 -8 -39.9 1.8l-256 224c-10 8.8",
        "-13.6 22.9 -8.9 35.3S50.7 288 64 288l111.5 0L98.6 467.4c-5.9 13.7 -1.5 29.7 10.6",
        "38.5s28.6 8 39.9 -1.8l256 -224c10 -8.8 13.6 -22.9 8.9 -35.3s-16.6 -20.7 -30",
        "-20.7l-111.5 0L349.4 44.6z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-circle-check` (512 x 512)
    private static let circleCheckPath = [
        "M256 512A256 256 0 1 0 256 0a256 256 0 1 0 0 512zM369 209L241 337c-9.4 9.4 -24.6 9.4",
        "-33.9 0l-64 -64c-9.4 -9.4 -9.4 -24.6 0 -33.9s24.6 -9.4 33.9 0l47 47L335 175c9.4 -9.4",
        "24.6 -9.4 33.9 0s9.4 24.6 0 33.9z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-wave-square` (640 x 512)
    private static let waveSquarePath = [
        "M128 64c0 -17.7 14.3 -32 32 -32l160 0c17.7 0 32 14.3 32 32l0 352 96 0 0 -160c0 -17.7",
        "14.3 -32 32 -32l128 0c17.7 0 32 14.3 32 32s-14.3 32 -32 32l-96 0 0 160c0 17.7 -14.3",
        "32 -32 32l-160 0c-17.7 0 -32 -14.3 -32 -32l0 -352 -96 0 0 160c0 17.7 -14.3 32 -32",
        "32L32 288c-17.7 0 -32 -14.3 -32 -32s14.3 -32 32 -32l96 0 0 -160z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-folder-open` (576 x 512)
    private static let folderOpenPath = [
        "M88.7 223.8L0 375.8 0 96C0 60.7 28.7 32 64 32l117.5 0c17 0 33.3 6.7 45.3 18.7l26.5",
        "26.5c12 12 28.3 18.7 45.3 18.7L416 96c35.3 0 64 28.7 64 64l0 32 -336 0c-22.8 0 -43.8",
        "12.1 -55.3 31.8zm27.6 16.1C122.1 230 132.6 224 144 224l400 0c11.5 0 22 6.1 27.7",
        "16.1s5.7 22.2 -.1 32.1l-112 192C453.9 474 443.4 480 432 480L32 480c-11.5 0 -22 -6.1",
        "-27.7 -16.1s-5.7 -22.2 .1 -32.1l112 -192z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-plus` (448 x 512)
    private static let plusPath = [
        "M256 80c0 -17.7 -14.3 -32 -32 -32s-32 14.3 -32 32l0 144L48 224c-17.7 0 -32 14.3 -32",
        "32s14.3 32 32 32l144 0 0 144c0 17.7 14.3 32 32 32s32 -14.3 32 -32l0 -144 144 0c17.7",
        "0 32 -14.3 32 -32s-14.3 -32 -32 -32l-144 0 0 -144z",
    ].joined(separator: " ")

    /// Font Awesome Free Solid `fa-gear` (512 x 512)
    private static let gearPath = [
        "M495.9 166.6c3.2 8.7 .5 18.4 -6.4 24.6l-43.3 39.4c1.1 8.3 1.7 16.8 1.7 25.4s-.6 17.1",
        "-1.7 25.4l43.3 39.4c6.9 6.2 9.6 15.9 6.4 24.6c-4.4 11.9 -9.7 23.3 -15.8 34.3l-4.7",
        "8.1c-6.6 11 -14 21.4 -22.1 31.2c-5.9 7.2 -15.7 9.6 -24.5 6.8l-55.7 -17.7c-13.4 10.3",
        "-28.2 18.9 -44 25.4l-12.5 57.1c-2 9.1 -9 16.3 -18.2 17.8c-13.8 2.3 -28 3.5 -42.5",
        "3.5s-28.7 -1.2 -42.5 -3.5c-9.2 -1.5 -16.2 -8.7 -18.2 -17.8l-12.5 -57.1c-15.8 -6.5",
        "-30.6 -15.1 -44 -25.4L83.1 425.9c-8.8 2.8 -18.6 .3 -24.5 -6.8c-8.1 -9.8 -15.5 -20.2",
        "-22.1 -31.2l-4.7 -8.1c-6.1 -11 -11.4 -22.4 -15.8 -34.3c-3.2 -8.7 -.5 -18.4 6.4",
        "-24.6l43.3 -39.4C64.6 273.1 64 264.6 64 256s.6 -17.1 1.7 -25.4L22.4 191.2c-6.9 -6.2",
        "-9.6 -15.9 -6.4 -24.6c4.4 -11.9 9.7 -23.3 15.8 -34.3l4.7 -8.1c6.6 -11 14 -21.4 22.1",
        "-31.2c5.9 -7.2 15.7 -9.6 24.5 -6.8l55.7 17.7c13.4 -10.3 28.2 -18.9 44 -25.4l12.5",
        "-57.1c2 -9.1 9 -16.3 18.2 -17.8C227.3 1.2 241.5 0 256 0s28.7 1.2 42.5 3.5c9.2 1.5",
        "16.2 8.7 18.2 17.8l12.5 57.1c15.8 6.5 30.6 15.1 44 25.4l55.7 -17.7c8.8 -2.8 18.6 -.3",
        "24.5 6.8c8.1 9.8 15.5 20.2 22.1 31.2l4.7 8.1c6.1 11 11.4 22.4 15.8 34.3zM256 336a80",
        "80 0 1 0 0 -160 80 80 0 1 0 0 160z",
    ].joined(separator: " ")
}

struct UIIconView: View {
    let icon: UIIcon
    var size: CGFloat = 14

    var body: some View {
        Image(nsImage: UIIcons.image(for: icon))
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}
