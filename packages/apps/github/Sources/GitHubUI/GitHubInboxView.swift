import GitHubCore
import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

/// The person's GitHub notifications: the list in the window's sidebar, and what is selected beside it.
struct GitHubInboxView: View {
    /// Below this the list and the details take turns.
    private static let sideBySideWidth: CGFloat = 860

    @Bindable var model: GitHubInboxModel
    @Binding var drafts: [String: String]
    let reconnect: () -> Void
    @FocusState private var keysFocused: Bool

    private var inbox: GitHubInbox { model.inbox }

    var body: some View {
        GeometryReader { geometry in
            let hasSidebar = inbox.access != .needsToken && geometry.size.width >= Self.sideBySideWidth
            Group {
                if inbox.access == .needsToken {
                    setup
                } else if hasSidebar {
                    HStack(spacing: 0) {
                        sidebar
                        page { detail(back: nil) }
                    }
                } else if model.selected != nil {
                    page { detail(back: { model.selection = nil }) }
                } else {
                    page { list }
                }
            }
            .onChange(of: hasSidebar, initial: true) { _, hasSidebar in model.sidebar.isAvailable = hasSidebar }
        }
        .clipped()
        .background { keys }
        .background { dialogs }
        .task(id: model.service.user?["login"].text) { await inbox.activate() }
        .task(id: inbox.access == .granted) { if inbox.access == .granted { await inbox.follow() } }
        .task(id: model.selected?.id) { await model.openSelection() }
        .accessibilityIdentifier("github.inbox")
    }

    /// Takes the inbox's keys. It lies behind the page and holds nothing, so a key typed into the search or a
    /// comment never reaches it: one of them takes a notification off GitHub for good.
    private var keys: some View {
        Color.clear
            .focusable().focusEffectDisabled().focused($keysFocused)
            .onKeyPress(phases: [.down, .repeat], action: handle)
            .accessibilityHidden(true)
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.key {
        case .downArrow: model.move(1); return .handled
        case .upArrow: model.move(-1); return .handled
        default: break
        }
        guard let key = GitHubInboxKey(characters: press.characters) else { return .ignored }
        // A held key moves through the list; it never marks one after another done.
        if press.phase == .repeat, key != .next, key != .previous { return .handled }
        model.perform(key)
        return .handled
    }

    @ViewBuilder private var dialogs: some View {
        GitHubInboxCleanUpDialog(inbox: inbox, isOpen: shows(.cleanUp))
        GitHubInboxClearedDialog(inbox: inbox, isOpen: shows(.cleared), open: { url in Task { try? await model.service.openURL(url) } })
        GitHubInboxAccessDialog(service: model.service, isOpen: shows(.access))
    }

    private func shows(_ sheet: GitHubInboxModel.Sheet) -> Binding<Bool> {
        Binding(get: { model.sheet == sheet }, set: { model.sheet = $0 ? sheet : nil })
    }

    // MARK: List

    /// As wide as the person drags its edge, on the ground of Nora's own sidebars.
    private var sidebar: some View {
        DraggablePanel(
            size: $model.sidebar.width, defaultSize: GitHubPanelSidebar().width,
            placement: .left, min: 240, max: 380, expand: .constant(model.sidebar.isVisible), expandable: false,
            backgroundColor: .themed { $0.window.sidebar }, showHandleWideArea: false,
            handleLabel: GHL("Inbox"), handleIdentifier: "github.inbox.sidebarResizeHandle"
        ) { list }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.themed { $0.window.background })
    }

    private var setup: some View {
        page {
            VStack(spacing: 0) {
                GitHubAccountMenu(service: model.service, reconnect: reconnect).padding(12).frame(maxWidth: .infinity, alignment: .trailing)
                GitHubInboxSetupView(inbox: inbox, openURL: { url in Task { try? await model.service.openURL(url) } })
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    search
                    menu
                    GitHubAccountMenu(service: model.service, reconnect: reconnect)
                }
                filters
                notices
            }
            .padding(8)
            content
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var search: some View {
        SearchBar(
            value: $model.query, placeholder: GHL("Search"), loading: inbox.isLoading, focusRequest: model.searchRequests,
            onSearch: { _ in keysFocused = true }
        )
        .onExitCommand { model.query = ""; keysFocused = true }
        .accessibilityIdentifier("github.inbox.search")
    }

    private var menu: some View {
        DropdownMenu(items: menuItems, placement: .bottomRight) {
            ActionIcon(icon: .moreHorizontal, title: GHL("Inbox options"), size: .custom(blockSize: 28, borderRadius: 6, size: 16))
        }
    }

    private func menuItems() -> [DropdownMenuItem] {
        let model = model
        var items: [DropdownMenuItem] = [
            DropdownMenuItem(key: "refresh", label: GHL("Refresh"), icon: .refresh01) { Task { await model.inbox.refresh() } },
            .divider(),
            DropdownMenuItem(key: "cleanUp", label: GHL("Clean Up…"), icon: .clean) { model.sheet = .cleanUp },
            .checkbox(key: "noise", label: GHL("Show Noise"), icon: .view, checked: model.showsNoise, closeOnClick: true) { model.showsNoise = $0 },
            DropdownMenuItem(key: "cleared", label: GHL("Cleared Notifications…"), icon: .clock04) { model.sheet = .cleared },
        ]
        if !model.inbox.hiddenRepositories.isEmpty {
            items += [.divider(), DropdownMenuItem(key: "access", label: GHL("Private Repositories…"), icon: GitHubIcons.security) { model.sheet = .access }]
        }
        return items
    }

    /// How many each filter leaves, where the sidebar is wide enough for the numbers; else they are in the tooltips.
    private var filters: some View {
        let counts = model.counts
        return ViewThatFits(in: .horizontal) {
            filters(counts, showsCounts: true)
            filters(counts, showsCounts: false)
        }
        .monospacedDigit()
        .accessibilityIdentifier("github.inbox.filter")
    }

    private func filters(_ counts: [GitHubInboxFilter: Int], showsCounts: Bool) -> some View {
        Segmented(
            options: GitHubInboxFilter.allCases.map { filter in
                let count = counts[filter] ?? 0
                return SegmentedOption(value: filter, label: showsCounts ? count > 99 ? "99+" : String(count) : nil, icon: filter.icon, title: "\(filter.title) · \(count)")
            },
            value: $model.filter, size: .small, block: true, styles: SegmentedStyles(itemPaddingInline: 5)
        )
    }

    // MARK: Notices

    @ViewBuilder private var notices: some View {
        if let error = inbox.error {
            notice(error, icon: .alert02, tone: .hueRed) {
                Button(GHL("Retry"), variant: .text, size: .small) { Task { await inbox.refresh() } }
            }
        } else if let error = model.service.error {
            notice(error, icon: .alert02, tone: .hueRed) {
                Button(GHL("Close"), variant: .text, size: .small) { model.service.dismissError() }
            }
        }
        if inbox.showsAccessNotice {
            notice(GHL("Private repositories out of sight: \(inbox.hiddenRepositories.count)"), icon: GitHubIcons.security) {
                Button(GHL("Allow…"), variant: .text, size: .small) { model.sheet = .access }
                    .accessibilityIdentifier("github.inbox.access")
                ActionIcon(icon: .cancel01, title: GHL("Close"), size: .small) { inbox.hideAccessNotice() }
            }
        }
        if let clearing = inbox.clearing {
            VStack(spacing: 0) {
                notice(GHL("Clearing \(clearing.done) of \(clearing.total)"), icon: .clean) {
                    Button(GHL("Stop"), variant: .text, size: .small) { inbox.stopClearing() }
                }
                Progress(percent: Double(clearing.done) / Double(max(1, clearing.total)) * 100, showInfo: false, strokeWidth: 2)
            }
        } else if !inbox.noise.isEmpty, !model.showsNoise {
            ListRow(ListItem(label: GHL("\(inbox.noise.count) folded away as noise"), icon: .clean) { _ in model.sheet = .cleanUp })
                .tooltip(GHL("Clean Up…"))
                .accessibilityIdentifier("github.inbox.cleanUp")
        }
    }

    /// A line over the list; more of them stack without taking its place.
    private func notice(_ message: String, icon: Hugeicon, tone: Color = .textSecondary, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 8) {
            Icon(icon, size: 14, color: tone)
            Text(message).monospacedDigit().lineLimit(3).textSelection(.enabled)
            Spacer(minLength: 0)
            HStack(spacing: 2, content: actions)
        }
        .font(.app(size: 12)).foregroundStyle(.textSecondary)
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
        .background(Color.themed { $0.content.controlBackground }, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    @ViewBuilder private var content: some View {
        if inbox.notifications.isEmpty, inbox.isLoading || inbox.access == .unknown, inbox.error == nil {
            GitHubSkeleton(rows: 6, sidebar: true, inset: 16).frame(maxHeight: .infinity, alignment: .top)
        } else if model.groups.isEmpty {
            Empty(model.query.isEmpty && model.filter == .all ? GHL("You're all caught up.") : GHL("No matching notifications."), icon: .inbox)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GitHubInboxList(model: model, focus: { keysFocused = true })
        }
    }

    // MARK: Details

    @ViewBuilder private func detail(back: (() -> Void)?) -> some View {
        if let selected = model.selected {
            GitHubInboxDetailView(model: model, notification: selected, drafts: $drafts, back: back)
        } else {
            Empty(GHL("Select a notification"), description: GHL("J and K move, E marks as done, S pins, M mutes."), icon: .inbox)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { keysFocused = true }
        }
    }
}
