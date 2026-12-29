import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

/// What the selected notification is about: an issue or a pull request in full, anything else as a
/// summary that leads to GitHub.
struct GitHubInboxDetailView: View {
    let model: GitHubInboxModel
    let notification: GitHubNotification
    @Binding var drafts: [String: String]
    /// Set where the details take the list's place.
    let back: (() -> Void)?

    private var service: GitHubService { model.service }
    private var item: GitHubValue? {
        notification.item(state: notification.threadKey.flatMap { model.inbox.states[$0] })
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if let item {
                if service.selectedItem?.itemKey == item.itemKey, service.detailNeedsAccess, notification.isPrivate {
                    access(to: item)
                } else if service.selectedItem?.itemKey == item.itemKey {
                    GitHubItemDetailView(service: service, item: service.detail ?? item, drafts: $drafts).id(item.itemKey)
                } else {
                    // The details load once the person stays on a notification.
                    GitHubDetailPlaceholder(item: item)
                }
            } else {
                summary
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("github.inbox.details")
    }

    private var bar: some View {
        let pinned = model.inbox.isPinned(notification.id)
        return HStack(spacing: 4) {
            if let back { GitHubIconButton(icon: .arrowLeft01, title: GHL("Back to Inbox"), action: back) }
            Text(notification.repository + (notification.number.map { " #\($0)" } ?? ""))
                .font(.app(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Text(verbatim: "· " + notification.reasonTitle).font(.app(size: 12)).foregroundStyle(.textSecondary).lineLimit(1)
            Spacer(minLength: 8)
            GitHubIconButton(icon: pinned ? .pinOff : .pin, title: pinned ? GHL("Unpin") : GHL("Pin")) { model.inbox.togglePin(notification.id) }
            GitHubIconButton(icon: .notificationOff01, title: GHL("Mute Thread")) { Task { await model.mute(notification.id) } }
            GitHubIconButton(icon: .linkSquare02, title: GHL("Open on GitHub")) { Task { await model.openOnGitHub(notification) } }
                .accessibilityIdentifier("github.details.openOnGitHub")
            Button(GHL("Done"), size: .small, icon: .tick02) { Task { await model.markDone(notification.id) } }
                .padding(.leading, 4)
                .tooltip(GHL("Mark as Done"))
                .accessibilityIdentifier("github.inbox.done")
        }
        .padding(.leading, back == nil ? 24 : 10).padding(.trailing, 24).frame(height: 48)
    }

    private func access(to item: GitHubValue) -> some View {
        ScrollArea {
            GitHubAccessView(service: service, title: GHL("Nora cannot see \(notification.repository) yet"),
                             explanation: GHL("It is a private repository, and your GitHub sign-in here does not reach it. Either way works:"),
                             owners: [notification.repository.repositoryParts.owner]) {
                guard await service.canRead(repository: notification.repository) else { return false }
                // Loading the details takes this view away, and its task with it.
                Task { await service.selectItem(item); await model.inbox.readMissingStates() }
                return true
            }
            .padding(32).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .id(item.itemKey)
    }

    private var summary: some View {
        VStack(spacing: 14) {
            Icon(notification.icon(state: nil), size: 34, color: .textSecondary)
            Text(notification.title).font(.app(size: 17, weight: .semibold)).multilineTextAlignment(.center).textSelection(.enabled)
            Text(verbatim: "\(notification.repository) · \(GitHubDateText.relative(notification.updatedAt))")
                .font(.app(size: 13)).foregroundStyle(.textSecondary)
            Button(GHL("Open on GitHub"), icon: .linkSquare02) { Task { await model.openOnGitHub(notification) } }
        }
        .frame(maxWidth: 460).padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What stands in for the details until they load: the title and state, then rows to come.
struct GitHubDetailPlaceholder: View {
    let item: GitHubValue

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.title).font(.app(size: 18, weight: .semibold)).lineLimit(3)
            GitHubStatePill(item: item)
            Skeleton(height: 72, radius: 8)
            SkeletonText(rows: 3)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
