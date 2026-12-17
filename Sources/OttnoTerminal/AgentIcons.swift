import AppKit
import PaneNavigator

// The agent icons come from Lobe Icons (https://github.com/lobehub/lobe-icons), MIT License,
// Copyright (c) 2023 LobeHub; see ThirdPartyLicenses/lobe-icons-MIT.txt. The path data is from
// packages/static-svg/icons/ at commit 5034719d101444e1e5931831bdc1a858c9111f8a:
// githubcopilot.svg (Copilot), claudecode.svg (Claude Code), codex.svg (Codex),
// antigravity.svg (Antigravity), kiro.svg (Kiro), opencode.svg (OpenCode), grok.svg (Grok), and
// muse.svg (Muse).
// The only change is that each arc command's large-arc and sweep flags are written as separate
// numbers, as in "0 0 1 3.046" for "013.046", because AppKit's SVG parser misreads the compact
// form. The data is split into pieces at command or parameter boundaries to fit the line
// length; the spaces that join them do not change the path.

/// Each agent's own icon: monochrome template images, so they take the label color and follow
/// light, dark, and profile appearances like SF Symbols do.
@MainActor
enum AgentIcons {
    /// The size of every icon, matching the artwork's 24 x 24 view box.
    static let size = NSSize(width: 24, height: 24)
    /// Shown in place of an icon whose artwork cannot be drawn.
    static let fallbackSymbol = "sparkles"

    private static var cache: [AgentKind: (image: NSImage, isBundled: Bool)] = [:]

    /// The agent's icon, or the fallback symbol if its artwork cannot be drawn.
    static func image(for agent: AgentKind) -> NSImage {
        entry(for: agent).image
    }

    /// Whether `image(for:)` is the agent's own artwork rather than the fallback symbol.
    static func isBundled(_ agent: AgentKind) -> Bool {
        entry(for: agent).isBundled
    }

    private static func entry(for agent: AgentKind) -> (image: NSImage, isBundled: Bool) {
        if let entry = cache[agent] { return entry }
        let artwork = artwork(for: agent)
        let entry = (image: artwork ?? fallback(for: agent), isBundled: artwork != nil)
        cache[agent] = entry
        return entry
    }

    private static func artwork(for agent: AgentKind) -> NSImage? {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">\
            <path fill-rule="evenodd" d="\(pathData(for: agent))"/></svg>
            """
        guard let image = NSImage(data: Data(svg.utf8)), image.isValid, image.size == size
        else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = agent.displayName
        return image
    }

    private static func fallback(for agent: AgentKind) -> NSImage {
        let image =
            NSImage(
                systemSymbolName: fallbackSymbol, accessibilityDescription: agent.displayName)
            ?? NSImage(size: size)
        image.isTemplate = true
        return image
    }

    private static func pathData(for agent: AgentKind) -> String {
        switch agent {
        case .copilot: copilotPath
        case .claude: claudeCodePath
        case .codex: codexPath
        case .antigravity: antigravityPath
        case .kiro: kiroPath
        case .opencode: openCodePath
        case .grok: grokPath
        case .muse: musePath
        }
    }

    /// githubcopilot.svg
    private static let copilotPath = [
        "M19.245 5.364c1.322 1.36 1.877 3.216 2.11 5.817.622 0 1.2.135 1.592.654l.73.964",
        "c.21.278.323.61.323.955v2.62c0 .339-.173.669-.453.868C20.239 19.602 16.157 21.5 12 21.5",
        "c-4.6 0-9.205-2.583-11.547-4.258-.28-.2-.452-.53-.453-.868v-2.62c0-.345.113-.679.321-.956",
        "l.73-.963c.392-.517.974-.654 1.593-.654l.029-.297",
        "c.25-2.446.81-4.213 2.082-5.52 2.461-2.54 5.71-2.851 7.146-2.864h.198",
        "c1.436.013 4.685.323 7.146 2.864zm-7.244 4.328",
        "c-.284 0-.613.016-.962.05-.123.447-.305.85-.57 1.108-1.05 1.023-2.316 1.18-2.994 1.18",
        "-.638 0-1.306-.13-1.851-.464-.516.165-1.012.403-1.044.996a65.882 65.882 0 0 0-.063 2.884",
        "l-.002.48",
        "c-.002.563-.005 1.126-.013 1.69.002.326.204.63.51.765 2.482 1.102 4.83 1.657 6.99 1.657",
        "2.156 0 4.504-.555 6.985-1.657a.854.854 0 0 0 .51-.766",
        "c.03-1.682.006-3.372-.076-5.053-.031-.596-.528-.83-1.046-.996-.546.333-1.212.464-1.85.464",
        "-.677 0-1.942-.157-2.993-1.18-.266-.258-.447-.661-.57-1.108-.32-.032-.64-.049-.96-.05z",
        "m-2.525 4.013c.539 0 .976.426.976.95v1.753c0 .525-.437.95-.976.95a.964.964 0 0 1-.976-.95",
        "v-1.752c0-.525.437-.951.976-.951zm5 0c.539 0 .976.426.976.95v1.753c0 .525-.437.95-.976.95",
        "a.964.964 0 0 1-.976-.95v-1.752c0-.525.437-.951.976-.951zM7.635 5.087",
        "c-1.05.102-1.935.438-2.385.906-.975 1.037-.765 3.668-.21 4.224.405.394 1.17.657 1.995.657",
        "h.09",
        "c.649-.013 1.785-.176 2.73-1.11.435-.41.705-1.433.675-2.47-.03-.834-.27-1.52-.63-1.813",
        "-.39-.336-1.275-.482-2.265-.394zm6.465.394",
        "c-.36.292-.6.98-.63 1.813-.03 1.037.24 2.06.675 2.47.968.957 2.136 1.104 2.776 1.11h.044",
        "c.825 0 1.59-.263 1.995-.657.555-.556.765-3.187-.21-4.224-.45-.468-1.335-.804-2.385-.906",
        "-.99-.088-1.875.058-2.265.394zM12 7.615c-.24 0-.525.015-.84.044.03.16.045.336.06.526",
        "l-.001.159a2.94 2.94 0 0 1-.014.25c.225-.022.425-.027.612-.028h.366",
        "c.187 0 .387.006.612.028-.015-.146-.015-.277-.015-.409.015-.19.03-.365.06-.526",
        "a9.29 9.29 0 0 0-.84-.044z",
    ].joined(separator: " ")

    /// claudecode.svg
    private static let claudeCodePath = [
        "M20.998 10.949H24v3.102h-3v3.028h-1.487V20H18v-2.921h-1.487V20H15v-2.921H9V20H7.488",
        "v-2.921H6V20H4.487v-2.921H3V14.05H0V10.95h3V5h17.998v5.949zM6 10.949h1.488V8.102H6v2.847z",
        "m10.51 0H18V8.102h-1.49v2.847z",
    ].joined(separator: " ")

    /// codex.svg
    private static let codexPath = [
        "M8.086.457a6.105 6.105 0 0 1 3.046-.415c1.333.153 2.521.72 3.564 1.7",
        "a.117.117 0 0 0 .107.029c1.408-.346 2.762-.224 4.061.366l.063.03.154.076",
        "c1.357.703 2.33 1.77 2.918 3.198.278.679.418 1.388.421 2.126",
        "a5.655 5.655 0 0 1-.18 1.631.167.167 0 0 0 .04.155 5.982 5.982 0 0 1 1.578 2.891",
        "c.385 1.901-.01 3.615-1.183 5.14l-.182.22",
        "a6.063 6.063 0 0 1-2.934 1.851.162.162 0 0 0-.108.102",
        "c-.255.736-.511 1.364-.987 1.992-1.199 1.582-2.962 2.462-4.948 2.451",
        "-1.583-.008-2.986-.587-4.21-1.736a.145.145 0 0 0-.14-.032c-.518.167-1.04.191-1.604.185",
        "a5.924 5.924 0 0 1-2.595-.622 6.058 6.058 0 0 1-2.146-1.781",
        "c-.203-.269-.404-.522-.551-.821",
        "a7.74 7.74 0 0 1-.495-1.283 6.11 6.11 0 0 1-.017-3.064.166.166 0 0 0 .008-.074",
        ".115.115 0 0 0-.037-.064 5.958 5.958 0 0 1-1.38-2.202 5.196 5.196 0 0 1-.333-1.589",
        "6.915 6.915 0 0 1 .188-2.132",
        "c.45-1.484 1.309-2.648 2.577-3.493.282-.188.55-.334.802-.438.286-.12.573-.22.861-.304",
        "a.129.129 0 0 0 .087-.087A6.016 6.016 0 0 1 5.635 2.31C6.315 1.464 7.132.846 8.086.457z",
        "m-.804 7.85a.848.848 0 0 0-1.473.842l1.694 2.965-1.688 2.848a.849.849 0 0 0 1.46.864",
        "l1.94-3.272a.849.849 0 0 0 .007-.854l-1.94-3.393zm5.446 6.24a.849.849 0 0 0 0 1.695h4.848",
        "a.849.849 0 0 0 0-1.696h-4.848z",
    ].joined(separator: " ")

    /// antigravity.svg
    private static let antigravityPath = [
        "M21.751 22.607c1.34 1.005 3.35.335 1.508-1.508",
        "C17.73 15.74 18.904 1 12.037 1 5.17 1 6.342 15.74.815 21.1",
        "c-2.01 2.009.167 2.511 1.507 1.506 5.192-3.517 4.857-9.714 9.715-9.714",
        "4.857 0 4.522 6.197 9.714 9.715z",
    ].joined(separator: " ")

    /// kiro.svg
    private static let kiroPath = [
        "M4.594 6.677C6.67-2.226 18.746-2.211 21.16 6.632",
        "c.353 1.297 1.725 7.582-1.673 13.747-1.545 2.797-5.841 5.49-6.99 1.883",
        "C8.6 25.477 3.315 24.1 5.789 18.609l-.318.143",
        "c-3.57 1.305-3.863-1.208-3.173-2.513.45-.84.727-1.335.937-1.897",
        ".353-.975.458-1.568.593-2.498.27-1.837.277-3.607.765-5.167zm8.37.01a.92.92 0 0 0-.81.428",
        "c-.217.323-.33.825-.33 1.462 0 .705.15 1.89 1.14 1.89h.008",
        "c.757 0 1.214-.705 1.214-1.89 0-.622-.127-1.125-.367-1.455a1.014 1.014 0 0 0-.855-.435z",
        "m4.08 0a.92.92 0 0 0-.81.428c-.217.323-.33.825-.33 1.462 0 .705.15 1.89 1.14 1.89h.008",
        "c.757 0 1.215-.705 1.215-1.89 0-.622-.128-1.125-.368-1.455a1.014 1.014 0 0 0-.855-.435z",
    ].joined(separator: " ")

    /// opencode.svg, which has no arcs.
    private static let openCodePath = "M16 6H8v12h8V6zm4 16H4V2h16v20z"

    /// grok.svg
    private static let grokPath = [
        "M9.27 15.29l7.978-5.897c.391-.29.95-.177 1.137.272.98 2.369.542 5.215-1.41 7.169",
        "-1.951 1.954-4.667 2.382-7.149 1.406l-2.711 1.257",
        "c3.889 2.661 8.611 2.003 11.562-.953 2.341-2.344 3.066-5.539 2.388-8.42l.006.007",
        "c-.983-4.232.242-5.924 2.75-9.383.06-.082.12-.164.179-.248l-3.301 3.305v-.01",
        "L9.267 15.292M7.623 16.723c-2.792-2.67-2.31-6.801.071-9.184",
        "1.761-1.763 4.647-2.483 7.166-1.425l2.705-1.25a7.808 7.808 0 0 0-1.829-1",
        "A8.975 8.975 0 0 0 5.984 5.83c-2.533 2.536-3.33 6.436-1.962 9.764",
        "1.022 2.487-.653 4.246-2.34 6.022-.599.63-1.199 1.259-1.682 1.925l7.62-6.815",
    ].joined(separator: " ")

    /// muse.svg, which has no arcs.
    private static let musePath = [
        "M5.91 3.869C6.777 3.869 7.396 4.546 7.396 5.607 7.396 6.669 7.225 7.626 6.941 9.659",
        "6.738 11.084 6.389 13.258 6.243 14.162 6.523 13.628 7.178 12.378 7.294 12.144 8.666",
        "9.375 10.096 6.901 10.508 6.246 11.054 5.372 11.535 5.021 12.278 5.021 12.664 5.022",
        "13.124 5.217 13.352 5.477 13.66 5.829 13.725 6.398 13.714 7.019 13.698 7.97 13.574",
        "9.486 13.405 11.177 13.33 11.929 13.185 13.466 13.087 14.496 13.965 12.925 15.591",
        "10.035 16.246 9.025 16.817 8.146 17.392 7.579 18.164 7.579 18.83 7.579 19.651 8.05",
        "19.603 9.302 19.531 11.149 19.264 15.174 19.143 16.979 19.96 15.79 21.033 14.029",
        "21.436 13.367 21.842 12.698 22.26 12.157 22.894 12.139 23.544 12.12 23.979 12.562",
        "23.999 13.244 24.019 13.927 23.612 14.694 23.072 15.565 22.486 16.511 21.831 17.523",
        "21.033 18.468 20.236 19.413 19.502 20.131 18.384 20.131 17.382 20.131 16.677 19.465",
        "16.628 18.246 16.602 17.607 16.723 16.234 16.814 15.16 16.92 13.917 17.048 12.717",
        "17.137 11.923 16.256 13.535 14.402 16.912 13.568 18.23 12.752 19.52 12.355 19.974",
        "11.493 19.975 10.631 19.975 10.253 19.354 10.241 18.42 10.227 17.407 10.988 11.324",
        "11.246 9.297 10.828 10.191 9.801 12.385 9.157 13.69 8.534 14.953 7.489 17.135 6.73",
        "18.393 6.184 19.298 5.57 19.975 4.66 19.975 3.75 19.975 3.236 19.363 3.236 18.379",
        "3.236 17.395 3.521 15.756 3.827 13.723 3.98 12.739 4.155 11.667 4.352 10.53 4.496",
        "9.708 4.746 8.26 4.9 7.371 4.2 8.461 2.941 10.423 2.558 11.014 2.131 11.671 1.749",
        "12.15 1.115 12.15 0.416 12.15 0 11.605 0 10.971 0 10.337 0.322 9.848 0.846 8.988 1.518",
        "7.883 2.726 6.377 3.388 5.586 4.168 4.654 4.947 3.869 5.91 3.869Z",
    ].joined(separator: " ")
}
