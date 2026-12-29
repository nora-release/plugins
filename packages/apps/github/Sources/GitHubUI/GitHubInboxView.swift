import GitHubCore
import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

/// The person's GitHub notifications: the list on the left, and what is selected on the right.
struct GitHubInboxView: View {
    private static let listWidth: CGFloat = 340
    /// Below this the list and the details take turns.
    private static let sideBySideWidth: CGFloat = 860

    @Bindable var model: GitHubInboxModel
    @Binding var drafts: [String: String]
    let reconnect: () -> Void
    @FocusState private var keysFocused: Bool

    private var inbox: GitHubInbox { model.inbox }

    var body: some View {
        GeometryReader { geometry in
            if inbox.access == .needsToken {
                VStack(spacing: 0) {
                    header
                    GitHubInboxSetupView(inbox: inbox, openURL: { url in Task { try? await model.service.openURL(url) } })
                }
            } else if geometry.size.width >= Self.sideBySideWidth {
                HStack(spacing: 0) {
                    list.frame(width: Self.listWidth)
                    Rectangle().fill(Color.themed { $0.content.border }).frame(width: 1)
                    detail(back: nil)
                }
            } else if model.selected != nil {
                detail(back: { model.selection = nil })
            } else {
                list
            }
        }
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

    private var header: some View {
        HStack(spacing: 8) {
            Text(GHL("Inbox")).font(.app(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            GitHubAccountMenu(service: model.service, reconnect: reconnect)
        }
        .padding(.horizontal, 14).frame(height: 52)
    }

    private var list: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 6) {
                search
                menu
            }
            .padding(.horizontal, 14)
            filters.padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            notices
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
            ActionIcon(icon: .moreHorizontal, title: GHL("Inbox options"), size: .custom(blockSize: 32, borderRadius: 8, size: 16))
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

    private var filters: some View {
        let counts = model.counts
        return Segmented(
            options: GitHubInboxFilter.allCases.map { filter in
                SegmentedOption(value: filter, label: String(counts[filter] ?? 0), icon: filter.icon, title: filter.title)
            },
            value: $model.filter, size: .small, block: true
        )
        .monospacedDigit()
        .accessibilityIdentifier("github.inbox.filter")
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
            notice(GHL("\(inbox.noise.count) folded away as noise"), icon: .clean) {
                Button(GHL("Clean Up…"), variant: .text, size: .small) { model.sheet = .cleanUp }
                    .accessibilityIdentifier("github.inbox.cleanUp")
            }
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
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 5)
        .background(Color.themed { $0.content.controlBackground })
        .overlay(alignment: .bottom) { Divider() }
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
