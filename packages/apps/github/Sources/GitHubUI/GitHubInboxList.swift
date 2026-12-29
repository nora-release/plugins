import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

/// The inbox's notifications, by repository.
struct GitHubInboxList: View {
    let model: GitHubInboxModel
    let focus: () -> Void
    @State private var clearingRepository: GitHubInboxGroup?

    var body: some View {
        let groups = model.groups
        ScrollViewReader { scroll in
            ScrollArea(scrollFade: .vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groups) { group in
                        GitHubInboxGroupHeader(group: group, isFolded: model.isFolded(group), toggle: { model.toggle(group) }) { clearingRepository = group }
                        if !model.isFolded(group) {
                            ForEach(group.notifications) { notification in
                                GitHubInboxRow(model: model, notification: notification, namesRepository: group.repository == nil, focus: focus)
                                    .id(notification.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 16)
            }
            .onChange(of: model.selection) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
        .background {
            GitHubClearRepositoryDialog(group: clearingRepository, clear: { model.inbox.clear($0.notifications) }, close: { clearingRepository = nil })
        }
        .accessibilityIdentifier("github.inbox.list")
    }
}

/// Asks before a whole repository's notifications leave GitHub.
private struct GitHubClearRepositoryDialog: View {
    let group: GitHubInboxGroup?
    let clear: (GitHubInboxGroup) -> Void
    let close: () -> Void
    /// Kept while the dialog closes, when there is no repository any more.
    @State private var shown: GitHubInboxGroup?

    var body: some View {
        let shown = group ?? shown
        Modal(
            open: group != nil, title: GHL("Mark everything here as done?"), width: 420,
            okText: GHL("Mark \(shown?.notifications.count ?? 0) as Done"), cancelText: GHL("Cancel"), okDanger: true,
            onOk: {
                if let group { clear(group) }
                close()
            },
            onCancel: close
        ) {
            VStack(alignment: .leading, spacing: 6) {
                if let repository = shown?.repository { Text(repository).font(.app(size: 13, weight: .medium)) }
                Text(GHL("They leave your GitHub notifications and cannot be brought back from here."))
                    .font(.app(size: 13)).foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: group) { _, group in if let group { self.shown = group } }
    }
}

/// A repository, or the pinned ones, whose notifications fold away under it as a project's conversations do.
private struct GitHubInboxGroupHeader: View {
    let group: GitHubInboxGroup
    let isFolded: Bool
    let toggle: () -> Void
    let clear: () -> Void

    var body: some View {
        ListRow(ListItem(
            label: group.repository ?? GHL("Pinned"), avatar: AnyView(picture), extra: String(group.notifications.count),
            actions: group.repository == nil ? nil : AnyView(ActionIcon(icon: .tick02, title: GHL("Mark all as done"), size: .small, action: clear)),
            expanded: !isFolded, onClick: { _ in toggle() }
        ))
        .padding(.top, 6)
        .accessibilityIdentifier("github.inbox.group.\(group.id)")
    }

    @ViewBuilder private var picture: some View {
        if let repository = group.repository {
            GitHubRepositoryOwnerAvatar(repository: repository, size: 16)
        } else {
            Icon(.pin, size: 16, color: .textSecondary)
        }
    }
}

struct GitHubInboxRow: View {
    let model: GitHubInboxModel
    let notification: GitHubNotification
    let namesRepository: Bool
    let focus: () -> Void
    @State private var hovering = false

    private var inbox: GitHubInbox { model.inbox }
    private var state: GitHubThreadState? { notification.threadKey.flatMap { inbox.states[$0] } }
    private var isSelected: Bool { model.selection == notification.id }
    private var isPinned: Bool { inbox.isPinned(notification.id) }

    var body: some View {
        let noise = inbox.noise[notification.id]
        ContextMenuTrigger(items: menu) {
            SwiftUI.Button { model.selection = notification.id; focus() } label: { label(noise: noise) }
                .buttonStyle(.plain)
                .overlay(alignment: .bottomTrailing) { buttons }
                .onHover { hovering = $0 }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(notification.isUnread ? "" : GHL("Read"))
        .accessibilityAction(named: GHL("Mark as Done")) { done() }
        .accessibilityIdentifier("github.inbox.row.\(notification.id)")
    }

    private func label(noise: GitHubNoiseRule?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Icon(notification.icon(state: state), size: 16, color: state?.status.color ?? .textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(notification.title).font(.app(size: 13)).foregroundStyle(notification.isUnread ? .textPrimary : .textSecondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    Text(details(noise: noise)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    if hovering {
                        Color.clear.frame(width: Self.buttonsWidth, height: 1)
                    } else {
                        Text(GitHubDateText.short(notification.updatedAt)).fixedSize()
                    }
                }
                .font(.app(size: 12)).foregroundStyle(.textTertiary)
            }
            .opacity(noise == nil ? 1 : 0.55)
        }
        .padding(.vertical, 7).padding(.horizontal, 12)
        .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
    }

    private var fill: Color {
        if isSelected { return .themed { $0.content.controlHover } }
        return .themed { $0.content.controlBackground }.opacity(hovering ? 1 : 0)
    }

    private static let buttonsWidth: CGFloat = 46

    /// In place of the time: the title never moves, nor lies under them.
    @ViewBuilder private var buttons: some View {
        if hovering {
            HStack(spacing: 2) {
                ActionIcon(icon: isPinned ? .pinOff : .pin, title: isPinned ? GHL("Unpin") : GHL("Pin"), size: .small) { inbox.togglePin(notification.id) }
                ActionIcon(icon: .tick02, title: GHL("Mark as Done"), size: .small, action: done)
            }
            .padding(.trailing, 6).padding(.bottom, 4)
        }
    }

    private func menu() -> [DropdownMenuItem] {
        let model = model, notification = notification
        var items = [
            DropdownMenuItem(key: "done", label: GHL("Mark as Done"), icon: .tick02) { Task { await model.markDone(notification.id) } },
            DropdownMenuItem(key: "pin", label: isPinned ? GHL("Unpin") : GHL("Pin"), icon: isPinned ? .pinOff : .pin) { model.inbox.togglePin(notification.id) },
            DropdownMenuItem(key: "mute", label: GHL("Mute Thread"), icon: .notificationOff01) { Task { await model.mute(notification.id) } },
            .divider(),
        ]
        if notification.number != nil {
            items.append(DropdownMenuItem(key: "handoff", label: GHL("Give to Nora"), icon: .sparkles) { Task { await model.handOff(notification) } })
        }
        items.append(DropdownMenuItem(key: "open", label: GHL("Open on GitHub"), icon: .linkSquare02) { Task { await model.openOnGitHub(notification) } })
        return items
    }

    private func done() { Task { await model.markDone(notification.id) } }

    private func details(noise: GitHubNoiseRule?) -> String {
        [namesRepository ? notification.repository : nil, notification.number.map { "#\($0)" }, noise?.title ?? notification.reasonTitle]
            .compactMap(\.self).joined(separator: " · ")
    }
}
