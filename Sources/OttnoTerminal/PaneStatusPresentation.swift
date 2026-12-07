import AppKit
import PaneNavigator

enum PaneNumberBadge {
    static func text(number: Int, focused: Bool) -> String {
        focused ? "\(number)  Active" : "\(number)"
    }

    static let activeFill = NSColor.labelColor
    static let activeText = NSColor.windowBackgroundColor
}

/// How a pane's status looks. The sidebar and the pane header share it so they never disagree.
/// Every state has its own symbol and words, so color is never the only signal.
struct PaneStatusStyle: Equatable {
    var symbol: String
    var tint: NSColor
    /// Short wording for tight spaces such as the pane header.
    var badge: String
    /// Full wording, as in the sidebar.
    var title: String
    var showsInHeader: Bool

    init(_ status: PaneStatus) {
        title = status.label
        switch status.kind {
        case .exited:
            symbol = "power"
            tint = .secondaryLabelColor
            badge = "Exited"
            showsInHeader = false
        case .shell:
            symbol = "terminal"
            tint = .secondaryLabelColor
            badge = "Shell"
            showsInHeader = false
        case .command:
            symbol = "gearshape"
            tint = .secondaryLabelColor
            badge = "Running"
            showsInHeader = false
        case .agent:
            showsInHeader = true
            switch status.phase {
            case .idle:
                symbol = "circle"
                tint = .secondaryLabelColor
                badge = "Ready"
            case .working:
                symbol = "ellipsis.circle.fill"
                tint = .systemBlue
                badge = "Working"
            case .done:
                symbol = "checkmark.circle.fill"
                tint = .systemGreen
                badge = "Done"
            case .error:
                symbol = "xmark.octagon.fill"
                tint = .systemRed
                badge = "Error"
            case .needsInput:
                tint = .systemOrange
                badge = "Needs you"
                switch status.attention ?? .question {
                case .permission: symbol = "hand.raised.fill"
                case .question: symbol = "questionmark.bubble.fill"
                case .auth: symbol = "key.fill"
                case .unspecified: symbol = "exclamationmark.bubble.fill"
                }
            }
        }
    }

    static func symbolImage(_ name: String, description: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
    }
}

extension AgentModeLevel {
    var symbolName: String {
        switch self {
        case .askFirst: "bubble.left.and.text.bubble.right"
        case .plan: "list.bullet.clipboard"
        case .autoEdit: "square.and.pencil"
        case .autonomous: "bolt.fill"
        case .unrestricted: "exclamationmark.shield.fill"
        }
    }
}

/// How the agent running in a pane looks: its own icon, then its mode level's symbol once the
/// mode is known, then its name and mode. The sidebar and the pane header share it. Plain
/// shells, other commands, and exited panes have none.
struct PaneAgentStyle: Equatable {
    /// An outline rather than a tinted fill keeps the agent apart from the state beside it.
    static let outline = NSColor.tertiaryLabelColor

    /// The agent, whose own icon leads the chip.
    var agent: AgentKind
    /// The mode level's symbol, after the agent's icon; nil while the mode is unknown.
    var modeSymbol: String?
    /// The agent's name alone, for a line too short for the mode's words.
    var name: String
    /// Short wording for the chip, as in "Copilot · Autopilot".
    var label: String
    /// Full wording for tooltips and VoiceOver, as in "Copilot autonomous mode (Autopilot)".
    var detail: String

    init?(_ status: PaneStatus) {
        guard let agent = status.agent, let label = status.agentLabel,
            let detail = status.agentDetail
        else { return nil }
        self.agent = agent
        name = agent.displayName
        self.label = label
        self.detail = detail
        modeSymbol = status.mode?.level.symbolName
    }
}

/// A small pill in the pane header: a leading glyph, an optional second symbol, and words, or
/// only the glyphs when space is short.
@MainActor
class PaneHeaderChipView: NSView {
    static let height: CGFloat = 16
    /// The square an SF Symbol at 9 points fits in.
    static let symbolSize: CGFloat = 10
    private static let glyphGap: CGFloat = 3
    private let leadingView = NSImageView()
    private let trailingView = NSImageView()
    private let textLabel = NSTextField(labelWithString: "")
    /// The words' own width, measured when they are set, since layout resizes the label.
    private var textWidth: CGFloat = 0
    private var leadingSize = PaneHeaderChipView.symbolSize
    private(set) var isCompact = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.cornerCurve = .continuous
        for view in [leadingView, trailingView] {
            view.imageScaling = .scaleProportionallyDown
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        trailingView.isHidden = true
        textLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        textLabel.textColor = .labelColor
        textLabel.lineBreakMode = .byClipping
        textLabel.setAccessibilityElement(false)
        addSubview(textLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    /// Shows `text` after `image`, drawn in a square of `imageSize` points and tinted, and after
    /// `trailingSymbol` when there is one. `detail` is the tooltip and the symbol's description.
    func show(
        image: NSImage?, imageSize: CGFloat = PaneHeaderChipView.symbolSize, tint: NSColor,
        trailingSymbol: String? = nil, text: String, detail: String, accessibilityLabel: String
    ) {
        textLabel.stringValue = text
        textLabel.sizeToFit()
        textWidth = ceil(textLabel.frame.width)
        leadingView.image = image
        leadingView.contentTintColor = tint
        leadingSize = imageSize
        trailingView.image = trailingSymbol.flatMap {
            PaneStatusStyle.symbolImage($0, description: detail, size: 9)
        }
        trailingView.contentTintColor = .secondaryLabelColor
        trailingView.isHidden = trailingView.image == nil
        toolTip = detail
        setAccessibilityLabel(accessibilityLabel)
        updateColors()
        needsLayout = true
    }

    /// The glyphs the chip shows, in order: one or two.
    var glyphs: [NSImage] {
        [leadingView.image, trailingView.isHidden ? nil : trailingView.image].compactMap { $0 }
    }

    private var glyphsWidth: CGFloat {
        leadingSize + (trailingView.isHidden ? 0 : Self.glyphGap + Self.symbolSize)
    }

    /// The width of the glyphs-only form.
    var compactWidth: CGFloat { 5 + glyphsWidth + 5 }

    var fullWidth: CGFloat { 6 + glyphsWidth + 3 + textWidth + 7 }

    func setCompact(_ compact: Bool) {
        guard compact != isCompact else { return }
        isCompact = compact
        textLabel.isHidden = compact
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let glyphsX: CGFloat = isCompact ? (bounds.width - glyphsWidth) / 2 : 6
        leadingView.frame = CGRect(
            x: glyphsX, y: (bounds.height - leadingSize) / 2, width: leadingSize,
            height: leadingSize)
        trailingView.frame = CGRect(
            x: leadingView.frame.maxX + Self.glyphGap, y: (bounds.height - Self.symbolSize) / 2,
            width: Self.symbolSize, height: Self.symbolSize)
        let textX = glyphsX + glyphsWidth + 3
        let textHeight = ceil(textLabel.frame.height)
        textLabel.frame = CGRect(
            x: textX, y: (bounds.height - textHeight) / 2,
            width: max(0, bounds.width - textX - 5), height: textHeight)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// Resolves the chip's colors for the current appearance.
    func updateColors() {}
}

/// The pane's state in its header, tinted like the sidebar's state chip.
@MainActor
final class PaneStatusChipView: PaneHeaderChipView {
    private(set) var style: PaneStatusStyle?

    func configure(status: PaneStatus?) {
        guard let status else {
            style = nil
            isHidden = true
            return
        }
        let style = PaneStatusStyle(status)
        self.style = style
        show(
            image: PaneStatusStyle.symbolImage(style.symbol, description: style.title, size: 9),
            tint: style.tint, text: style.badge, detail: style.title,
            accessibilityLabel: "Status: \(style.title)")
    }

    override func updateColors() {
        guard let style else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = style.tint.withAlphaComponent(0.16).cgColor
        }
    }
}

/// The agent running in the pane and its mode, in the header beside the state: the agent's own
/// icon, then the mode level's symbol once the mode is known, then the words.
@MainActor
final class PaneAgentChipView: PaneHeaderChipView {
    /// The agent's icon is a little larger than a symbol, so its detail stays legible.
    static let iconSize: CGFloat = 12
    private(set) var style: PaneAgentStyle?

    func configure(status: PaneStatus?) {
        guard let style = status.flatMap(PaneAgentStyle.init) else {
            self.style = nil
            isHidden = true
            return
        }
        self.style = style
        show(
            image: AgentIcons.image(for: style.agent), imageSize: Self.iconSize,
            tint: .labelColor, trailingSymbol: style.modeSymbol, text: style.label,
            detail: style.detail, accessibilityLabel: "Agent: \(style.detail)")
    }

    override func updateColors() {
        guard style != nil else { return }
        layer?.borderWidth = 1
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = PaneAgentStyle.outline.cgColor
        }
    }
}
