import AppKit
import PaneNavigator
import Testing

@testable import OttnoTerminal

/// Points in the artwork's 24 x 24 view box, with y growing downward, that each upstream shape
/// fills or leaves empty. They were checked against an independent render of the unmodified
/// upstream paths and sit at least 0.4 units from any edge. The Codex points right of and below
/// its "_" are empty when AppKit misreads compact arc flags, so they catch a lost arc fix.
private let probes: [AgentKind: (filled: [CGPoint], empty: [CGPoint])] = [
    .copilot: (
        // The eyes, an ear, and the top of the helmet.
        filled: [
            .init(x: 9.5, y: 15), .init(x: 14.5, y: 15), .init(x: 1, y: 15), .init(x: 12, y: 4),
        ],
        // The face between and below the eyes, the goggles, and outside.
        empty: [
            .init(x: 12, y: 15), .init(x: 12, y: 18.5), .init(x: 7.5, y: 7.5),
            .init(x: 16.5, y: 7.5), .init(x: 12, y: 1), .init(x: 12, y: 23),
        ]
    ),
    .claude: (
        // The body, both arms, and a leg.
        filled: [
            .init(x: 12, y: 9), .init(x: 1.5, y: 12.5), .init(x: 22.5, y: 12.5),
            .init(x: 5.25, y: 18.5),
        ],
        // The eye slots, the gaps between legs, and above the head.
        empty: [
            .init(x: 6.75, y: 9.5), .init(x: 17.25, y: 9.5), .init(x: 6.75, y: 18.5),
            .init(x: 12, y: 18.5), .init(x: 12, y: 3),
        ]
    ),
    .codex: (
        // The body around the cutouts, including right of and below the "_".
        filled: [
            .init(x: 4, y: 12), .init(x: 11, y: 12), .init(x: 15, y: 9), .init(x: 12, y: 3),
            .init(x: 5, y: 6.5), .init(x: 2.5, y: 9), .init(x: 9, y: 2.5),
            .init(x: 15, y: 18.5), .init(x: 18, y: 19.5), .init(x: 21.5, y: 15),
            .init(x: 15, y: 21.5), .init(x: 19, y: 15.4),
        ],
        // Both arms and the point of the ">", the "_", and outside the corners.
        empty: [
            .init(x: 7.45, y: 10.4), .init(x: 8.45, y: 12.1), .init(x: 7.45, y: 13.8),
            .init(x: 13.5, y: 15.4), .init(x: 15.15, y: 15.4), .init(x: 16.8, y: 15.4),
            .init(x: 0.5, y: 0.5), .init(x: 23.5, y: 23.5),
        ]
    ),
    .antigravity: (
        // The arch's crown and both sides.
        filled: [
            .init(x: 12, y: 6), .init(x: 12, y: 10), .init(x: 6, y: 15), .init(x: 18, y: 15),
        ],
        // Under the arch, and beside its top.
        empty: [
            .init(x: 12, y: 17), .init(x: 12, y: 21), .init(x: 2, y: 4), .init(x: 22, y: 4),
        ]
    ),
    .kiro: (
        // Between the eyes and the body.
        filled: [
            .init(x: 15, y: 8.6), .init(x: 15, y: 14), .init(x: 8, y: 12), .init(x: 11, y: 18),
            .init(x: 20, y: 12),
        ],
        // The eyes, and outside.
        empty: [
            .init(x: 13, y: 8.6), .init(x: 17.1, y: 8.6), .init(x: 2, y: 2), .init(x: 22.5, y: 3),
            .init(x: 1, y: 22),
        ]
    ),
    .opencode: (
        // All four sides of the frame.
        filled: [
            .init(x: 6, y: 12), .init(x: 18, y: 12), .init(x: 12, y: 4), .init(x: 12, y: 20),
        ],
        // The opening in the middle, and outside each side.
        empty: [
            .init(x: 12, y: 12), .init(x: 9, y: 7), .init(x: 15, y: 17), .init(x: 2, y: 12),
            .init(x: 22, y: 12), .init(x: 12, y: 1), .init(x: 12, y: 23),
        ]
    ),
    .grok: (
        // The left arc and its top, the lower bowl, the right stroke, and the upper slash.
        filled: [
            .init(x: 4.5, y: 12), .init(x: 12, y: 4.5), .init(x: 8, y: 6.5),
            .init(x: 13, y: 19.75), .init(x: 20.5, y: 12), .init(x: 18.5, y: 17.5),
        ],
        // Inside the left arc, inside the bowl, and outside the corners.
        empty: [
            .init(x: 9, y: 9), .init(x: 14.5, y: 6.5), .init(x: 16, y: 15), .init(x: 1, y: 1),
            .init(x: 23, y: 12), .init(x: 2, y: 18), .init(x: 12, y: 23), .init(x: 18.5, y: 2),
        ]
    ),
    .muse: (
        // The left hook, the three peaks, two downstrokes, and the tail.
        filled: [
            .init(x: 2, y: 10.5), .init(x: 5.5, y: 5.5), .init(x: 12, y: 6),
            .init(x: 18, y: 8.5), .init(x: 6, y: 16), .init(x: 15, y: 12),
            .init(x: 21.5, y: 14.5),
        ],
        // Between the peaks, above the tail, under the hook, in the last valley, and outside.
        empty: [
            .init(x: 9, y: 6), .init(x: 15, y: 8), .init(x: 20, y: 6), .init(x: 1.5, y: 16),
            .init(x: 14.5, y: 18), .init(x: 12, y: 22), .init(x: 1, y: 1), .init(x: 23, y: 23),
        ]
    ),
]

/// Draws the icon at 2 pixels per point and returns each pixel's opacity, row by row from the
/// top.
@MainActor
private func opacity(of agent: AgentKind) throws -> [[CGFloat]] {
    let pixels = 48
    let rep = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    AgentIcons.image(for: agent).draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return (0..<pixels).map { y in
        (0..<pixels).map { x in rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
    }
}

@MainActor
@Test func everyAgentHasItsOwnTemplateIconAtTheArtworksSize() {
    for agent in AgentKind.allCases {
        let image = AgentIcons.image(for: agent)
        #expect(AgentIcons.isBundled(agent), "\(agent)")
        #expect(image.isValid, "\(agent)")
        #expect(image.isTemplate, "\(agent)")
        #expect(image.size == NSSize(width: 24, height: 24), "\(agent)")
        #expect(image.accessibilityDescription == agent.displayName)
        // One image per agent, so every chip and card shares it.
        #expect(AgentIcons.image(for: agent) === image)
    }
}

@MainActor
@Test func agentIconsDrawTheirUpstreamShapes() throws {
    var drawings: [AgentKind: [[CGFloat]]] = [:]
    for agent in AgentKind.allCases {
        let alpha = try opacity(of: agent)
        drawings[agent] = alpha
        let covered = alpha.joined().filter { $0 > 0.5 }.count
        let coverage = Double(covered) / Double(48 * 48)
        #expect(coverage > 0.1 && coverage < 0.9, "\(agent) covers \(coverage)")

        let points = try #require(probes[agent], "\(agent) has no probes")
        // The pixel that contains the point.
        func isFilled(_ point: CGPoint) -> Bool {
            alpha[Int((point.y * 2).rounded(.down))][Int((point.x * 2).rounded(.down))] > 0.5
        }
        for point in points.filled {
            #expect(isFilled(point), "\(agent) should fill \(point)")
        }
        for point in points.empty {
            #expect(!isFilled(point), "\(agent) should leave \(point) empty")
        }
    }

    // No agent shows another's icon.
    let agents = AgentKind.allCases
    for (index, agent) in agents.enumerated() {
        for other in agents[(index + 1)...] {
            let a = try #require(drawings[agent]).joined()
            let b = try #require(drawings[other]).joined()
            let differing = zip(a, b).filter { abs($0 - $1) > 0.5 }.count
            #expect(differing > 100, "\(agent) and \(other) differ in \(differing) pixels")
        }
    }
}
