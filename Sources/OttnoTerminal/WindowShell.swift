import AppKit
import PaneNavigator

/// Sidebar visibility, width and list options, stored apart from the restored workspace so
/// pane layout snapshots keep their format.
struct NavigatorPreferences {
    static let visibleKey = "ai.ottno.terminal.navigator.visible"
    static let widthKey = "ai.ottno.terminal.navigator.width"
    static let filterKey = "ai.ottno.terminal.navigator.filter"
    static let densityKey = "ai.ottno.terminal.navigator.density"
    static let sessionFilesKey = "ai.ottno.terminal.navigator.sessionFiles"
    static let defaultWidth: CGFloat = 240
    static let widthRange: ClosedRange<CGFloat> = 220...360

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// No override means the navigator follows the presence of agents in this window.
    var visibilityOverride: Bool? {
        get { defaults.object(forKey: Self.visibleKey) as? Bool }
        nonmutating set { defaults.set(newValue, forKey: Self.visibleKey) }
    }

    var width: CGFloat {
        get {
            guard let stored = defaults.object(forKey: Self.widthKey) as? Double,
                stored.isFinite
            else { return Self.defaultWidth }
            return Self.clamp(CGFloat(stored))
        }
        nonmutating set { defaults.set(Double(Self.clamp(newValue)), forKey: Self.widthKey) }
    }

    var filter: NavigatorFilter {
        get {
            defaults.string(forKey: Self.filterKey).flatMap(NavigatorFilter.init(rawValue:)) ?? .all
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.filterKey) }
    }

    var density: NavigatorDensity {
        get {
            defaults.string(forKey: Self.densityKey).flatMap(NavigatorDensity.init(rawValue:))
                ?? .rich
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.densityKey) }
    }

    /// Reading the agent's own session files is on by default and can be switched off.
    var readsSessionFiles: Bool {
        get {
            defaults.object(forKey: Self.sessionFilesKey) == nil
                || defaults.bool(forKey: Self.sessionFilesKey)
        }
        nonmutating set { defaults.set(newValue, forKey: Self.sessionFilesKey) }
    }

    static func clamp(_ width: CGFloat) -> CGFloat {
        min(max(width, widthRange.lowerBound), widthRange.upperBound)
    }
}

/// Hosts the tiling grid below the title bar. The grid keeps laying itself out from its own
/// bounds, so showing, hiding or resizing the sidebar changes only the space it is given.
@MainActor
final class GridContainerView: NSView {
    let grid: TerminalGridView

    init(grid: TerminalGridView) {
        self.grid = grid
        super.init(frame: grid.frame)
        grid.autoresizingMask = []
        addSubview(grid)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func layout() {
        super.layout()
        let frame = gridFrame
        if grid.frame != frame {
            grid.frame = frame
        }
    }

    /// The space the grid gets: everything below the title bar. Derived from this view's own
    /// size so it stays right in the middle of a layout pass.
    var gridSize: NSSize {
        NSSize(width: max(0, bounds.width), height: max(0, bounds.height - safeAreaInsets.top))
    }

    private var gridFrame: NSRect {
        NSRect(origin: .zero, size: gridSize)
    }
}

@MainActor
final class GridContainerViewController: NSViewController {
    let gridContainer: GridContainerView

    init(grid: TerminalGridView) {
        gridContainer = GridContainerView(grid: grid)
        super.init(nibName: nil, bundle: nil)
        view = gridContainer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }
}

/// The window's content: a native sidebar beside the tiling grid.
@MainActor
final class TerminalShellViewController: NSSplitViewController {
    let sidebarItem: NSSplitViewItem
    let contentItem: NSSplitViewItem
    let gridContainer: GridContainerView
    var onSidebarGeometryChanged: (() -> Void)?
    var onSidebarWidthChosen: ((CGFloat) -> Void)?

    init(sidebar: NSViewController, grid: TerminalGridView) {
        let container = GridContainerViewController(grid: grid)
        gridContainer = container.gridContainer
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        contentItem = NSSplitViewItem(viewController: container)
        super.init(nibName: nil, bundle: nil)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        sidebarItem.minimumThickness = NavigatorPreferences.widthRange.lowerBound
        sidebarItem.maximumThickness = NavigatorPreferences.widthRange.upperBound
        sidebarItem.canCollapse = true
        sidebarItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 260)
        sidebarItem.allowsFullHeightLayout = true
        contentItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 250)
        addSplitViewItem(sidebarItem)
        addSplitViewItem(contentItem)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    var sidebarWidth: CGFloat {
        guard !sidebarItem.isCollapsed, let sidebar = splitView.arrangedSubviews.first else {
            return 0
        }
        // setPosition measures the divider in the split view, not the inset sidebar content.
        return sidebar.frame.maxX - splitView.bounds.minX
    }

    func setSidebarWidth(_ width: CGFloat) {
        guard !sidebarItem.isCollapsed else { return }
        splitView.setPosition(NavigatorPreferences.clamp(width), ofDividerAt: 0)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        onSidebarGeometryChanged?()
        // Only a drag on the divider is the operator choosing a width.
        if let type = NSApp.currentEvent?.type, type == .leftMouseDragged || type == .leftMouseUp,
            !sidebarItem.isCollapsed
        {
            onSidebarWidthChosen?(sidebarWidth)
        }
    }
}
