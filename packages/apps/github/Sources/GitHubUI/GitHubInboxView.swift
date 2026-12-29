import GitHubCore
import SwiftUI

/// The person's GitHub notifications: the list on the left, and what is selected on the right.
struct GitHubInboxView: View {
    private static let listWidth: CGFloat = 340
    /// Below this the list and the details take turns.
    private static let sideBySideWidth: CGFloat = 860

    @Bindable var model: GitHubInboxModel
    @Binding var drafts: [String: String]
    var searchFocused: FocusState<Bool>.Binding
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
                    Rectangle().fill(GitHubPanelStyle.divider).frame(width: 1)
                    detail(back: nil)
                }
            } else if model.selected != nil {
                detail(back: { model.selection = nil })
            } else {
                list
            }
        }
        .background { keys }
        .background(GitHubPanelStyle.background)
        .task(id: model.service.user?["login"].text) { await inbox.activate() }
        .task(id: inbox.access == .granted) { if inbox.access == .granted { await inbox.follow() } }
        .task(id: model.selected?.id) { await model.openSelection() }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .cleanUp: GitHubInboxCleanUpView(inbox: inbox)
            case .access: GitHubInboxAccessSheet(service: model.service)
            case .cleared: GitHubInboxClearedView(inbox: inbox, open: { url in Task { try? await model.service.openURL(url) } })
            }
        }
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
        if key == .search { searchFocused.wrappedValue = true } else { model.perform(key) }
        return .handled
    }

    // MARK: List

    private var header: some View {
        HStack(spacing: 8) {
            Text(GHL("Inbox")).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            GitHubAccountMenu(service: model.service, reconnect: reconnect)
        }
        .padding(.leading, 16).padding(.trailing, 14).frame(height: 52)
    }

    private var list: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 6) {
                search
                menu
            }
            .padding(.leading, 14).padding(.trailing, 10)
            filters.padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 8)
            Rectangle().fill(GitHubPanelStyle.divider).frame(height: 1)
            notices
            content
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var search: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(.tertiary)
            TextField(GHL("Search"), text: $model.query)
                .textFieldStyle(.plain).multilineTextAlignment(.leading)
                .focused(searchFocused)
                .onSubmit { keysFocused = true }
                .onExitCommand { model.query = ""; keysFocused = true }
                .accessibilityIdentifier("github.inbox.search")
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10).frame(height: 30)
        .background(GitHubPanelStyle.control, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(GitHubPanelStyle.controlBorder))
    }

    private var menu: some View {
        ZStack {
            if inbox.isLoading { ProgressView().controlSize(.small) } else {
                Menu {
                    Button(GHL("Refresh")) { Task { await inbox.refresh() } }
                    Divider()
                    Button(GHL("Clean Up…")) { model.sheet = .cleanUp }
                    Toggle(GHL("Show Noise"), isOn: $model.showsNoise)
                    Button(GHL("Cleared Notifications…")) { model.sheet = .cleared }
                    if !inbox.hiddenRepositories.isEmpty {
                        Divider()
                        Button(GHL("Private Repositories…")) { model.sheet = .access }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(GHL("Inbox options"))
            }
        }
        .frame(width: 30, height: 30)
    }

    private var filters: some View {
        let counts = model.counts
        return HStack(spacing: 2) {
            ForEach(GitHubInboxFilter.allCases) { filter in
                let selected = model.filter == filter
                Button { model.filter = filter } label: {
                    HStack(spacing: 4) {
                        GitHubIcon(kind: filter.icon, size: 13)
                        Text(String(counts[filter] ?? 0)).monospacedDigit()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(maxWidth: .infinity).frame(height: 24)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 6).fill(GitHubPanelStyle.selectedSegment)
                                .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(filter.title)
                .accessibilityLabel(filter.title)
                .accessibilityValue(String(counts[filter] ?? 0))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("github.inbox.filter.\(filter.rawValue)")
            }
        }
        .padding(3)
        .background(GitHubPanelStyle.labelFill, in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: Notices

    @ViewBuilder private var notices: some View {
        if let error = inbox.error {
            notice {
                Image(systemName: "exclamationmark.triangle")
                Text(error).lineLimit(3).textSelection(.enabled)
                Spacer(minLength: 4)
                Button(GHL("Retry")) { Task { await inbox.refresh() } }.buttonStyle(.borderless)
            }
        } else if let error = model.service.error {
            notice {
                Image(systemName: "exclamationmark.triangle")
                Text(error).lineLimit(3).textSelection(.enabled)
                Spacer(minLength: 4)
                Button(GHL("Close")) { model.service.dismissError() }.buttonStyle(.borderless)
            }
        }
        if inbox.showsAccessNotice {
            notice {
                GitHubIcon(kind: .security, size: 14)
                Text(GHL("Private repositories out of sight: \(inbox.hiddenRepositories.count)")).monospacedDigit().lineLimit(1)
                Spacer(minLength: 4)
                Button(GHL("Allow…")) { model.sheet = .access }.buttonStyle(.borderless)
                    .accessibilityIdentifier("github.inbox.access")
                Button { inbox.hideAccessNotice() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                    .buttonStyle(.borderless).help(GHL("Close")).accessibilityLabel(GHL("Close"))
            }
        }
        if let clearing = inbox.clearing {
            VStack(spacing: 0) {
                notice {
                    Text(GHL("Clearing \(clearing.done) of \(clearing.total)")).monospacedDigit()
                    Spacer(minLength: 4)
                    Button(GHL("Stop")) { inbox.stopClearing() }.buttonStyle(.borderless)
                }
                ProgressView(value: Double(clearing.done), total: Double(clearing.total)).progressViewStyle(.linear).controlSize(.mini).labelsHidden()
            }
        } else if !inbox.noise.isEmpty, !model.showsNoise {
            notice {
                GitHubIcon(kind: .clean, size: 14)
                Text(GHL("\(inbox.noise.count) folded away as noise")).monospacedDigit().lineLimit(1)
                Spacer(minLength: 4)
                Button(GHL("Clean Up…")) { model.sheet = .cleanUp }.buttonStyle(.borderless)
                    .accessibilityIdentifier("github.inbox.cleanUp")
            }
        }
    }

    private func notice(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8, content: content)
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(GitHubPanelStyle.labelFill.opacity(0.6))
    }

    @ViewBuilder private var content: some View {
        if inbox.notifications.isEmpty, inbox.isLoading || inbox.access == .unknown, inbox.error == nil {
            GitHubSkeleton(rows: 6, sidebar: true, inset: 16).frame(maxHeight: .infinity, alignment: .top)
        } else if model.groups.isEmpty {
            VStack(spacing: 10) {
                GitHubIcon(kind: .inbox, size: 28).foregroundStyle(.tertiary)
                Text(model.query.isEmpty && model.filter == .all ? GHL("You're all caught up.") : GHL("No matching notifications."))
                    .font(.system(size: 14, weight: .semibold))
            }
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
            VStack(spacing: 10) {
                GitHubIcon(kind: .inbox, size: 30).foregroundStyle(.tertiary)
                Text(GHL("Select a notification")).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                Text(GHL("J and K move, E marks as done, S pins, M mutes.")).font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GitHubPanelStyle.detail)
            .contentShape(Rectangle())
            .onTapGesture { keysFocused = true }
        }
    }
}
