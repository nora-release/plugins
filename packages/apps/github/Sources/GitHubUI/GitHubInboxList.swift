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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(groups) { group in
                        GitHubInboxGroupHeader(group: group) { clearingRepository = group }
                        ForEach(group.notifications) { notification in
                            GitHubInboxRow(model: model, notification: notification, namesRepository: group.repository == nil, focus: focus)
                                .id(notification.id)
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

private struct GitHubInboxGroupHeader: View {
    let group: GitHubInboxGroup
    let clear: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let repository = group.repository {
                let parts = repository.repositoryParts
                GitHubRepositoryOwnerAvatar(repository: repository, size: 18)
                (Text(parts.owner + "/").foregroundStyle(.textSecondary).fontWeight(.regular) + Text(parts.name))
                    .lineLimit(1).truncationMode(.middle)
            } else {
                Icon(.pin, size: 14, color: .textSecondary).frame(width: 18, height: 18)
                Text(GHL("Pinned"))
            }
            Text(String(group.notifications.count)).fontWeight(.regular).monospacedDigit().foregroundStyle(.textTertiary)
            Spacer(minLength: 0)
            if group.repository != nil {
                GitHubIconButton(icon: .tick02, title: GHL("Mark all as done"), action: clear).opacity(hovering ? 1 : 0)
            }
        }
        .font(.app(size: 12, weight: .semibold))
        .padding(.leading, 8).padding(.trailing, 4).padding(.top, 10).frame(height: 38)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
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
            HStack(alignment: .top, spacing: 9) {
                Icon(notification.icon(state: state), size: 15, color: state?.status.color ?? .textSecondary).frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(notification.title)
                        .font(.app(size: 13, weight: .medium)).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(details(noise: noise))
                        .font(.app(size: 11)).foregroundStyle(.textSecondary).lineLimit(1).truncationMode(.tail)
                }
                .opacity(noise == nil ? 1 : 0.55)
            }
            .padding(8)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) { buttons }
            .contentShape(Rectangle())
            .onTapGesture { model.selection = notification.id; focus() }
            .onHover { hovering = $0 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selection = notification.id }
        .accessibilityAction(named: GHL("Mark as Done")) { done() }
        .accessibilityIdentifier("github.inbox.row.\(notification.id)")
    }

    private var fill: Color {
        if isSelected { return .themed { $0.content.controlHover } }
        return hovering ? .themed { $0.content.controlBackground } : .clear
    }

    /// Over the title's end, on a ground of their own, so nothing moves under the pointer.
    @ViewBuilder private var buttons: some View {
        if hovering || isPinned {
            HStack(spacing: 2) {
                GitHubIconButton(icon: isPinned && hovering ? .pinOff : .pin, title: isPinned ? GHL("Unpin") : GHL("Pin")) { inbox.togglePin(notification.id) }
                if hovering { GitHubIconButton(icon: .tick02, title: GHL("Mark as Done"), action: done) }
            }
            .padding(2)
            .background(hovering ? Color.themed { $0.content.surface } : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(4)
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
        [namesRepository ? notification.repository : nil, notification.number.map { "#\($0)" }, noise?.title ?? notification.reasonTitle,
         GitHubDateText.short(notification.updatedAt)].compactMap(\.self).joined(separator: " · ")
    }
}
