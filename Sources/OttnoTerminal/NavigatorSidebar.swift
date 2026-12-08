import AppKit
import PaneNavigator
import SwiftUI
import TileLayout

/// The operator's map of every pane in the window.
struct NavigatorSidebarView: View {
    @Bindable var model: NavigatorModel
    @FocusState private var listFocused: Bool
    @LocalState private var highlighted: PaneID?

    var body: some View {
        VStack(spacing: 0) {
            NavigatorHeader(model: model)
            content
            NavigatorFooter(model: model)
        }
    }

    @ViewBuilder
    private var content: some View {
        let arrangement = model.arrangement
        if arrangement.isEmpty {
            EmptyNavigatorState(filter: model.effectiveFilter)
        } else {
            let ids = arrangement.attention.map(\.id) + arrangement.panes.map(\.id)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        let urgent = arrangement.attention.filter { $0.attentionLevel == .urgent }
                        let review = arrangement.attention.filter { $0.attentionLevel == .review }
                        if !urgent.isEmpty {
                            SectionTitle(text: "Needs you", count: urgent.count)
                            cards(urgent)
                        }
                        if !review.isEmpty {
                            SectionTitle(text: "Ready to review", count: review.count)
                            cards(review)
                        }
                        if !arrangement.panes.isEmpty {
                            SectionTitle(
                                text: sectionTitle(for: arrangement),
                                count: arrangement.panes.count)
                            cards(arrangement.panes)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                    .animation(.snappy(duration: 0.25), value: ids)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($listFocused)
                .onKeyPress(.upArrow) { moveHighlight(-1, in: ids) }
                .onKeyPress(.downArrow) { moveHighlight(1, in: ids) }
                .onKeyPress(.return) { activateHighlight() }
                .onKeyPress(.space) { activateHighlight() }
                .onChange(of: highlighted) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: nil) }
                }
            }
            .accessibilityLabel("Panes")
        }
    }

    private func sectionTitle(for arrangement: NavigatorArrangement) -> String {
        switch model.effectiveFilter {
        case .working: "Working"
        case .all: arrangement.attention.isEmpty ? "Panes" : "Other panes"
        case .needsYou: "Needs you"
        }
    }

    private func cards(_ entries: [NavigatorEntry]) -> some View {
        ForEach(entries) { entry in
            PaneCard(
                entry: entry, density: model.density,
                isHighlighted: listFocused && highlighted == entry.id,
                actions: PaneCardActions(
                    focus: { model.focus(entry.id) },
                    close: { model.close(entry.id) },
                    setLabels: { name, note in
                        model.setLabels(name: name, note: note, for: entry.id)
                    }
                )
            )
            .id(entry.id)
        }
    }

    private func moveHighlight(_ delta: Int, in ids: [PaneID]) -> KeyPress.Result {
        guard !ids.isEmpty else { return .ignored }
        let focusedID = model.entries.first(where: \.isFocused)?.id
        let current = (highlighted ?? focusedID).flatMap { ids.firstIndex(of: $0) }
        let next =
            current.map { min(max($0 + delta, 0), ids.count - 1) }
            ?? (delta > 0 ? 0 : ids.count - 1)
        highlighted = ids[next]
        return .handled
    }

    private func activateHighlight() -> KeyPress.Result {
        guard let highlighted else { return .ignored }
        model.focus(highlighted)
        return .handled
    }
}

private struct SectionTitle: View {
    let text: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
            Text("\(count)").foregroundStyle(.tertiary)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .textCase(.uppercase)
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct NavigatorHeader: View {
    @Bindable var model: NavigatorModel

    var body: some View {
        let summary = model.summary
        let hasActivity = summary.needYou + summary.toReview + summary.working > 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if hasActivity {
                        SummaryStats(summary: summary)
                        Text(summary.text).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(summary.text).font(.headline)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary.text)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                densityMenu
            }
            if model.showsFilters {
                Picker("Show", selection: $model.filter) {
                    ForEach(NavigatorFilter.allCases, id: \.self) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel("Show panes")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private var densityMenu: some View {
        Menu {
            Picker("Card detail", selection: $model.density) {
                ForEach(NavigatorDensity.allCases, id: \.self) { density in
                    Text(density.title).tag(density)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "list.bullet.rectangle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Card detail")
        .accessibilityLabel("Card detail")
    }
}

/// Counts of panes that need you, have a result to review, and are working.
private struct SummaryStats: View {
    let summary: NavigatorSummary

    var body: some View {
        HStack(spacing: 6) {
            stat(summary.needYou, symbol: "hand.raised.fill", tint: .systemOrange)
            stat(summary.toReview, symbol: "checkmark.circle.fill", tint: .systemGreen)
            stat(summary.working, symbol: "ellipsis.circle.fill", tint: .systemBlue)
        }
    }

    @ViewBuilder
    private func stat(_ count: Int, symbol: String, tint: NSColor) -> some View {
        if count > 0 {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(nsColor: tint))
                Text("\(count)")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color(nsColor: tint).opacity(0.20)))
        }
    }
}

private struct EmptyNavigatorState: View {
    let filter: NavigatorFilter

    var body: some View {
        VStack {
            switch filter {
            case .needsYou:
                ContentUnavailableView(
                    "Nothing needs you", systemImage: "checkmark.circle",
                    description: Text("Panes waiting for permission or an answer appear here."))
            case .working:
                ContentUnavailableView(
                    "No agent is working", systemImage: "ellipsis.circle",
                    description: Text("Panes whose agent is busy appear here."))
            case .all:
                ContentUnavailableView("No panes", systemImage: "rectangle.split.3x3")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PaneCardActions {
    var focus: () -> Void
    var close: () -> Void
    var setLabels: (String?, String?) -> Void
}

private struct PaneCard: View {
    let entry: NavigatorEntry
    let density: NavigatorDensity
    let isHighlighted: Bool
    let actions: PaneCardActions

    @LocalState private var editor: LabelEditor.Field?
    @Environment(\.colorSchemeContrast) private var contrast

    private var style: PaneStatusStyle { PaneStatusStyle(entry.status) }
    private var tint: Color { Color(nsColor: style.tint) }
    private var isAgent: Bool { entry.status.agent != nil }
    private var level: AttentionLevel { entry.attentionLevel }

    var body: some View {
        VStack(alignment: .leading, spacing: density == .rich ? 7 : 4) {
            titleRow
            if density == .rich {
                richDetails
            } else {
                compactDetail
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .overlay(outline)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { actions.focus() }
        .contextMenu { menu }
        .popover(item: $editor, arrowEdge: .trailing) { field in
            LabelEditor(
                entry: entry, initialField: field,
                onSave: { name, note in
                    actions.setLabels(name, note)
                    editor = nil
                },
                onCancel: { editor = nil })
        }
        .help(abbreviatedPath)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.accessibilityLabel)
        .accessibilityAddTraits(entry.isFocused ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { actions.focus() }
        .accessibilityAction(named: "Rename") { editor = .name }
        .accessibilityAction(named: "Edit intent") { editor = .note }
        .accessibilityAction(named: "Close pane") { actions.close() }
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            NumberBadge(number: entry.number, isFocused: entry.isFocused)
            Text(entry.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .simultaneousGesture(TapGesture(count: 2).onEnded { editor = .name })
            Spacer(minLength: 4)
            if density == .compact || !isAgent {
                statusChip(compact: true)
            } else {
                ElapsedText(status: entry.status)
            }
        }
    }

    @ViewBuilder
    private var richDetails: some View {
        if let intent = entry.intent, intent != entry.displayTitle {
            Text(intent)
                .font(.system(size: 12))
                .foregroundStyle(entry.intentIsOperatorAuthored ? .primary : .secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        if isAgent {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    statusChip(compact: false)
                    agentBadge.fixedSize()
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 4) {
                    statusChip(compact: false)
                    agentBadge
                }
            }
        }
        if let message = entry.status.message,
            entry.status.phase == .needsInput || entry.status.phase == .error
        {
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        PathRow(entry: entry)
    }

    @ViewBuilder
    private var agentBadge: some View {
        if let agent = PaneAgentStyle(entry.status) { AgentBadge(style: agent, text: agent.label) }
    }

    /// One line: the agent, then the intent or the folder. The intent keeps its room first:
    /// the badge shows the mode's words only when at least `compactIntentWidth` points of the
    /// intent fit beside it, and otherwise only the agent's icon, the mode's symbol, and the
    /// agent's name. The folder, which the title often shows already, shortens before the badge
    /// does.
    @ViewBuilder
    private var compactDetail: some View {
        if let intent = entry.intent, intent != entry.displayTitle {
            if let agent = PaneAgentStyle(entry.status) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        AgentBadge(style: agent, text: agent.label).fixedSize()
                        compactIntent(intent).fixedSize()
                    }
                    HStack(spacing: 6) {
                        AgentBadge(style: agent, text: agent.label).fixedSize()
                        compactIntent(intent)
                            .frame(
                                idealWidth: Self.compactIntentWidth, maxWidth: .infinity,
                                alignment: .leading)
                    }
                    HStack(spacing: 6) {
                        AgentBadge(style: agent, text: agent.name).fixedSize()
                        compactIntent(intent)
                    }
                }
            } else {
                compactIntent(intent)
            }
        } else {
            HStack(spacing: 6) {
                if let agent = PaneAgentStyle(entry.status) {
                    ViewThatFits(in: .horizontal) {
                        AgentBadge(style: agent, text: agent.label).fixedSize()
                        AgentBadge(style: agent, text: agent.name).fixedSize()
                    }
                    .layoutPriority(1)
                }
                PathRow(entry: entry)
            }
        }
    }

    /// About 20 characters of the intent, enough to recognize it.
    private static let compactIntentWidth: CGFloat = 120

    private func compactIntent(_ intent: String) -> some View {
        Text(intent)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func statusChip(compact: Bool) -> some View {
        if isAgent {
            let base = compact ? style.badge : style.title
            let text =
                if let progress = entry.status.progress, entry.status.phase == .working {
                    "\(base) \(progress)%"
                } else {
                    base
                }
            StatusChip(style: style, text: text)
        } else {
            Label(entry.status.label, systemImage: style.symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var background: some View {
        let fill: Color =
            if entry.isFocused {
                Color.accentColor.opacity(0.09)
            } else if level != .none {
                tint.opacity(0.10)
            } else {
                Color.primary.opacity(0.05)
            }
        return RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill)
    }

    private var outline: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ZStack {
            if level != .none {
                shape.strokeBorder(tint.opacity(0.55), lineWidth: 1)
            } else if contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 1)
            }
            if isHighlighted {
                shape.inset(by: -2).strokeBorder(
                    Color(nsColor: .keyboardFocusIndicatorColor),
                    lineWidth: 2)
            }
        }
    }

    private var abbreviatedPath: String {
        (entry.workingDirectory as NSString).abbreviatingWithTildeInPath
    }

    @ViewBuilder
    private var menu: some View {
        Button("Focus Pane") { actions.focus() }
        Divider()
        Button("Rename…") { editor = .name }
        Button("Edit Intent…") { editor = .note }
        if entry.operatorName != nil || entry.operatorNote != nil {
            Button("Clear Name and Intent") { actions.setLabels(nil, nil) }
        }
        Divider()
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.workingDirectory, forType: .string)
        }
        Divider()
        Button("Close Pane", role: .destructive) { actions.close() }
    }
}

private struct NumberBadge: View {
    let number: Int
    let isFocused: Bool

    var body: some View {
        Text(PaneNumberBadge.text(number: number, focused: isFocused))
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(isFocused ? Color(nsColor: PaneNumberBadge.activeText) : .secondary)
            .lineLimit(1)
            .frame(minWidth: 20, minHeight: 20)
            .padding(.horizontal, isFocused ? 6 : 2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isFocused
                            ? Color(nsColor: PaneNumberBadge.activeFill)
                            : Color.primary.opacity(0.10))
            )
            .fixedSize()
            .accessibilityHidden(true)
    }
}

private struct StatusChip: View {
    let style: PaneStatusStyle
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { Color(nsColor: style.tint) }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: style.symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .symbolEffect(.pulse, options: .repeating, isActive: isWorking && !reduceMotion)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(tint.opacity(0.20)))
        .fixedSize()
    }

    private var isWorking: Bool { style.symbol == "ellipsis.circle.fill" }
}

/// The agent's own icon, its mode level's symbol once the mode is known, and its name with the
/// mode, outlined to set it apart from the state chip as in the pane header. The tooltip adds
/// the shared level and the agent's own name for the mode.
private struct AgentBadge: View {
    let style: PaneAgentStyle
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 3) {
                Image(nsImage: AgentIcons.image(for: style.agent))
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: PaneAgentChipView.iconSize, height: PaneAgentChipView.iconSize)
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                if let modeSymbol = style.modeSymbol {
                    Image(systemName: modeSymbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .overlay(Capsule().strokeBorder(Color(nsColor: PaneAgentStyle.outline), lineWidth: 1))
        .help(style.detail)
    }
}

private struct ElapsedText: View {
    let status: PaneStatus

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            if let text = status.elapsedDescription(now: context.date) {
                Text(text)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct PathRow: View {
    let entry: NavigatorEntry

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "folder")
            Text(entry.folderName).lineLimit(1).truncationMode(.middle)
            if let branch = entry.gitBranch {
                Image(systemName: "arrow.triangle.branch")
                Text(branch).lineLimit(1).truncationMode(.middle)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

private struct LabelEditor: View {
    enum Field: Identifiable {
        case name, note
        var id: Self { self }
    }

    let entry: NavigatorEntry
    let initialField: Field
    let onSave: (String?, String?) -> Void
    let onCancel: () -> Void

    @LocalState private var name: String
    @LocalState private var note: String
    @FocusState private var focus: Field?

    init(
        entry: NavigatorEntry, initialField: Field,
        onSave: @escaping (String?, String?) -> Void, onCancel: @escaping () -> Void
    ) {
        self.entry = entry
        self.initialField = initialField
        self.onSave = onSave
        self.onCancel = onCancel
        _name = LocalState(wrappedValue: entry.operatorName ?? "")
        _note = LocalState(wrappedValue: entry.operatorNote ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pane \(entry.number)").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("Name").font(.caption).foregroundStyle(.secondary)
                TextField("Name", text: $name, prompt: Text(entry.displayTitle))
                    .labelsHidden()
                    .focused($focus, equals: .name)
                    .onSubmit(save)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Intent").font(.caption).foregroundStyle(.secondary)
                TextField(
                    "Intent", text: $note, prompt: Text("What is this pane for?"),
                    axis: .vertical
                )
                .labelsHidden()
                .lineLimit(3...6)
                .focused($focus, equals: .note)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 280)
        .onAppear { focus = initialField }
        .onChange(of: name) { _, value in
            if value.count > UntrustedText.labelLimit {
                name = String(value.prefix(UntrustedText.labelLimit))
            }
        }
        .onChange(of: note) { _, value in
            if value.count > UntrustedText.noteLimit {
                note = String(value.prefix(UntrustedText.noteLimit))
            }
        }
    }

    private func save() {
        onSave(name, note)
    }
}

private struct NavigatorFooter: View {
    @Bindable var model: NavigatorModel

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Button(action: { model.requestNewPane() }) {
                    HStack(spacing: 5) {
                        UIIconView(icon: .plus, size: 10)
                        Text("New Pane")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
                .help("New Pane (⌘T)")
                .accessibilityLabel("New Pane")

                Spacer(minLength: 4)

                FooterIconButton(
                    icon: model.soundsEnabled ? .volumeHigh : .volumeXmark,
                    label: model.soundsEnabled ? "Mute sound effects" : "Enable sound effects",
                    isDimmed: !model.soundsEnabled,
                    action: { model.requestToggleSounds() }
                )

                FooterIconButton(
                    icon: .gear,
                    label: "Settings…",
                    tooltip: "Settings (⌘,)",
                    action: { model.requestSettings() }
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }
}

private struct FooterIconButton: View {
    let icon: UIIcon
    let label: String
    var tooltip: String?
    var isDimmed: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            UIIconView(icon: icon, size: 12)
                .foregroundStyle(isDimmed ? .tertiary : .secondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(tooltip ?? label)
        .accessibilityLabel(label)
    }
}

/// Hosts the sidebar in the split view. It never sizes the window.
@MainActor
final class NavigatorSidebarViewController: NSHostingController<NavigatorSidebarView> {
    init(model: NavigatorModel) {
        super.init(rootView: NavigatorSidebarView(model: model))
        sizingOptions = []
        title = "Panes"
    }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
