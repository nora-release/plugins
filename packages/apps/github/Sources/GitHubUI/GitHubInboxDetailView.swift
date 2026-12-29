import GitHubCore
import SwiftUI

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
            Rectangle().fill(GitHubPanelStyle.divider).frame(height: 1)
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
        .background(GitHubPanelStyle.detail)
        .accessibilityIdentifier("github.inbox.details")
    }

    private var bar: some View {
        let pinned = model.inbox.isPinned(notification.id)
        return HStack(spacing: 4) {
            if let back { GitHubInboxButton(icon: .back, title: GHL("Back to Inbox"), action: back) }
            Text(notification.repository + (notification.number.map { " #\($0)" } ?? ""))
                .font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Text(verbatim: "· " + notification.reasonTitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            GitHubInboxButton(icon: pinned ? .unpin : .pin, title: pinned ? GHL("Unpin") : GHL("Pin")) { model.inbox.togglePin(notification.id) }
            GitHubInboxButton(icon: .mute, title: GHL("Mute Thread")) { Task { await model.mute(notification.id) } }
            Button { Task { await model.markDone(notification.id) } } label: {
                HStack(spacing: 5) {
                    GitHubIcon(kind: .done, size: 14)
                    Text(GHL("Done")).font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(GitHubPanelStyle.labelFill, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain).padding(.leading, 4)
            .help(GHL("Mark as Done"))
            .accessibilityIdentifier("github.inbox.done")
        }
        .padding(.leading, back == nil ? 20 : 10).padding(.trailing, 14).frame(height: 48)
    }

    private func access(to item: GitHubValue) -> some View {
        ScrollView {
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
            GitHubIcon(kind: notification.icon(state: nil), size: 34).foregroundStyle(.secondary)
            Text(notification.title).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center).textSelection(.enabled)
            Text(verbatim: "\(notification.repository) · \(GitHubDateText.relative(notification.updatedAt))")
                .font(.system(size: 12.5)).foregroundStyle(.secondary)
            Button(GHL("Open on GitHub")) { Task { await model.openOnGitHub(notification) } }.controlSize(.large)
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
            Text(item.title).font(.system(size: 18, weight: .semibold)).lineLimit(3)
            GitHubStatePill(item: item)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0 ..< 4, id: \.self) { row in
                    RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06))
                        .frame(maxWidth: row == 3 ? 260 : .infinity).frame(height: row == 0 ? 72 : 14)
                }
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
