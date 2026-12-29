import GitHubCore
import SwiftUI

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
        .confirmationDialog(GHL("Mark everything here as done?"), isPresented: Binding(get: { clearingRepository != nil }, set: { if !$0 { clearingRepository = nil } }),
                            presenting: clearingRepository) { group in
            Button(GHL("Mark \(group.notifications.count) as Done"), role: .destructive) { model.inbox.clear(group.notifications) }
        } message: { group in
            Text(GHL("They leave your GitHub notifications and cannot be brought back from here.") + (group.repository.map { "\n\($0)" } ?? ""))
        }
        .accessibilityIdentifier("github.inbox.list")
    }
}

private struct GitHubInboxGroupHeader: View {
    let group: GitHubInboxGroup
    let clear: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let repository = group.repository {
                let column = GitHubBoardColumn(repository: repository, items: [])
                GitHubRepositoryOwnerAvatar(column: column, size: 18)
                (Text(column.owner + "/").foregroundStyle(.secondary).fontWeight(.regular) + Text(column.name))
                    .lineLimit(1).truncationMode(.middle)
            } else {
                GitHubIcon(kind: .pin, size: 14).foregroundStyle(.secondary).frame(width: 18, height: 18)
                Text(GHL("Pinned"))
            }
            Text(String(group.notifications.count)).fontWeight(.regular).monospacedDigit().foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            if group.repository != nil {
                GitHubInboxButton(icon: .done, title: GHL("Mark all as done"), action: clear).opacity(hovering ? 1 : 0)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.leading, 8).padding(.trailing, 4).padding(.top, 10).frame(height: 38)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(group.repository ?? "")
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
        HStack(alignment: .top, spacing: 9) {
            GitHubIcon(kind: notification.icon(state: state), size: 15)
                .foregroundStyle(tint).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(notification.title)
                    .font(.system(size: 12.5, weight: .medium)).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(details(noise: noise))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            .opacity(noise == nil ? 1 : 0.55)
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .background(isSelected ? GitHubBoardStyle.selectedRow : hovering ? GitHubBoardStyle.labelFill.opacity(0.7) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topTrailing) { buttons }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { model.selection = notification.id; focus() }
        .onHover { hovering = $0 }
        .contextMenu { menu }
        .help(notification.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selection = notification.id }
        .accessibilityAction(named: GHL("Mark as Done")) { done() }
        .accessibilityIdentifier("github.inbox.row.\(notification.id)")
    }

    /// Over the title's end, on the row's own ground, so nothing moves under the pointer.
    @ViewBuilder private var buttons: some View {
        if hovering || isPinned {
            HStack(spacing: 2) {
                GitHubInboxButton(icon: isPinned && hovering ? .unpin : .pin, title: isPinned ? GHL("Unpin") : GHL("Pin")) { inbox.togglePin(notification.id) }
                if hovering { GitHubInboxButton(icon: .done, title: GHL("Mark as Done"), action: done) }
            }
            .padding(2)
            .background(hovering ? AnyShapeStyle(GitHubBoardStyle.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 7))
            .padding(4)
        }
    }

    @ViewBuilder private var menu: some View {
        Button(GHL("Mark as Done"), action: done)
        Button(isPinned ? GHL("Unpin") : GHL("Pin")) { inbox.togglePin(notification.id) }
        Button(GHL("Mute Thread")) { Task { await model.mute(notification.id) } }
        Divider()
        if notification.number != nil {
            Button(GHL("Give to Nora")) { Task { await model.handOff(notification) } }
        }
        Button(GHL("Open on GitHub")) { Task { await model.openOnGitHub(notification) } }
    }

    private func done() { Task { await model.markDone(notification.id) } }

    private var tint: Color {
        switch state?.status {
        case .merged: .purple
        case .closed: .red
        case .draft: .secondary
        case .open: GitHubBoardStyle.open
        case nil: .secondary
        }
    }

    private func details(noise: GitHubNoiseRule?) -> String {
        [namesRepository ? notification.repository : nil, notification.number.map { "#\($0)" }, noise?.title ?? notification.reasonTitle,
         GitHubDateText.short(notification.updatedAt)].compactMap(\.self).joined(separator: " · ")
    }
}

/// A small icon button of the inbox.
struct GitHubInboxButton: View {
    let icon: GitHubIconKind
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            GitHubIcon(kind: icon, size: 15)
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 26, height: 24)
                .background(hovering ? GitHubBoardStyle.labelFill : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}
