import Foundation
import GitHubCore
import Hugeicons
import Observation

/// Which notifications the inbox shows.
enum GitHubInboxFilter: String, CaseIterable, Identifiable {
    case all, participating, pullRequests, issues, other

    var id: Self { self }

    var title: String {
        switch self {
        case .all: GHL("All")
        case .participating: GHL("Participating")
        case .pullRequests: GHL("Pull requests")
        case .issues: GHL("Issues")
        case .other: GHL("Everything else")
        }
    }

    var icon: Hugeicon {
        switch self {
        case .all: .inbox
        case .participating: .at
        case .pullRequests: GitHubIcons.pullRequest
        case .issues: GitHubIcons.issue
        case .other: GitHubIcons.other
        }
    }

    func includes(_ notification: GitHubNotification) -> Bool {
        switch self {
        case .all: true
        case .participating: notification.isParticipating
        case .pullRequests: notification.kind == .pullRequest
        case .issues: notification.kind == .issue
        case .other: notification.kind != .pullRequest && notification.kind != .issue
        }
    }
}

/// The pinned notifications, or one repository's.
struct GitHubInboxGroup: Identifiable, Equatable {
    /// Nil for the pinned ones, which come from any repository.
    let repository: String?
    let notifications: [GitHubNotification]

    var id: String { repository?.lowercased() ?? "" }

    /// The pinned first, then each repository, the one with the newest notification on top.
    static func groups(_ notifications: [GitHubNotification], isPinned: (String) -> Bool) -> [Self] {
        let sorted = notifications.sorted { $0.updatedAt > $1.updatedAt }
        let pinned = sorted.filter { isPinned($0.id) }
        var order: [String] = [], rows: [String: [GitHubNotification]] = [:]
        for notification in sorted where !isPinned(notification.id) {
            let key = notification.repository.lowercased()
            if rows[key] == nil { order.append(key) }
            rows[key, default: []].append(notification)
        }
        return (pinned.isEmpty ? [] : [Self(repository: nil, notifications: pinned)])
            + order.compactMap { key in rows[key].map { Self(repository: $0[0].repository, notifications: $0) } }
    }
}

/// What the person is looking at in the inbox.
@Observable @MainActor
final class GitHubInboxModel {
    enum Sheet: String, Identifiable { case cleanUp, cleared, access; var id: Self { self } }

    let service: GitHubService
    var filter = GitHubInboxFilter.all
    var query = ""
    /// Whether the noise is listed among the rest instead of folded away.
    var showsNoise = false
    var selection: String?
    var sheet: Sheet?
    /// The list, beside the details.
    var sidebar = GitHubPanelSidebar()
    /// The groups whose notifications are folded away, by id.
    private var foldedGroups: Set<String> = []
    /// Counts the times the search was asked for; each puts the keyboard there.
    private(set) var searchRequests = 0

    init(service: GitHubService) { self.service = service }

    var inbox: GitHubInbox { service.inbox }
    /// What the details show, which stay when it leaves the list on its own.
    var selected: GitHubNotification? { selection.flatMap(inbox.thread) }

    /// Everything but the noise and what the search leaves out, before the filter.
    private var candidates: [GitHubNotification] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return inbox.notifications.filter { notification in
            (showsNoise || inbox.noise[notification.id] == nil)
                && (query.isEmpty || notification.title.localizedCaseInsensitiveContains(query)
                    || notification.repository.localizedCaseInsensitiveContains(query)
                    || notification.number.map { "#\($0)".contains(query) } ?? false)
        }
    }

    var groups: [GitHubInboxGroup] {
        GitHubInboxGroup.groups(candidates.filter(filter.includes), isPinned: inbox.isPinned)
    }

    var counts: [GitHubInboxFilter: Int] {
        let candidates = candidates
        return Dictionary(uniqueKeysWithValues: GitHubInboxFilter.allCases.map { filter in (filter, candidates.count(where: filter.includes)) })
    }

    /// Brings the list into sight, then puts the keyboard in its search field.
    func focusSearch() {
        let hidden = sidebar.isAvailable ? !sidebar.isVisible : selection != nil
        if sidebar.isAvailable { sidebar.isVisible = true } else { selection = nil }
        guard hidden else { searchRequests += 1; return }
        Task {
            // A list that was folded away takes no keyboard until it has begun to open.
            try? await Task.sleep(for: .milliseconds(80))
            searchRequests += 1
        }
    }

    /// A search looks into the folded groups too.
    func isFolded(_ group: GitHubInboxGroup) -> Bool { query.isEmpty && foldedGroups.contains(group.id) }

    func toggle(_ group: GitHubInboxGroup) { foldedGroups.formSymmetricDifference([group.id]) }

    /// Selects the next or the previous notification in the order they are listed.
    func move(_ step: Int) {
        let rows = groups.flatMap(\.notifications)
        guard !rows.isEmpty else { return }
        defer { foldedGroups.subtract(groups.filter { $0.notifications.contains { $0.id == selection } }.map(\.id)) }
        guard let index = rows.firstIndex(where: { $0.id == selection }) else {
            selection = (step > 0 ? rows.first : rows.last)?.id
            return
        }
        selection = rows[min(max(index + step, 0), rows.count - 1)].id
    }

    func markDone(_ id: String) async {
        stepPast(id)
        await inbox.markDone(id)
    }

    func mute(_ id: String) async {
        stepPast(id)
        await inbox.mute(id)
    }

    /// Selects the one after it, or before the last, so the person goes on without the pointer.
    private func stepPast(_ id: String) {
        guard selection == id else { return }
        let rows = groups.flatMap(\.notifications)
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        selection = index + 1 < rows.count ? rows[index + 1].id : index > 0 ? rows[index - 1].id : nil
    }

    /// Opens what is selected in the details, once the person has stayed on it for a moment.
    func openSelection() async {
        guard let selected, let item = selected.item(state: selected.threadKey.flatMap { inbox.states[$0] }) else {
            await service.dismissDetails(); return
        }
        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
        guard service.selectedItem?.itemKey != item.itemKey else { return }
        await service.selectItem(item)
    }

    /// Reads the discussion of an issue or pull request, then hands it to Nora.
    func handOff(_ notification: GitHubNotification) async {
        guard let item = notification.item(state: nil) else { return }
        selection = notification.id
        if service.detail?.itemKey != item.itemKey || service.isLoadingDetail { await service.selectItem(item) }
        await service.handToNora()
    }

    func openOnGitHub(_ notification: GitHubNotification) async { try? await service.openURL(notification.webURL) }

    func perform(_ key: GitHubInboxKey) {
        switch key {
        case .next: move(1)
        case .previous: move(-1)
        case .refresh: Task { await inbox.refresh() }
        case .done: if let selection { Task { await markDone(selection) } }
        case .mute: if let selection { Task { await mute(selection) } }
        case .pin: if let selection { inbox.togglePin(selection) }
        case .open: if let selected { Task { await openOnGitHub(selected) } }
        case .search: focusSearch()
        }
    }
}

/// The inbox's keys, the ones GitHub's own notifications page and Inbox share.
enum GitHubInboxKey: Equatable {
    case next, previous, done, mute, pin, open, refresh, search

    init?(characters: String) {
        switch characters.lowercased() {
        case "j": self = .next
        case "k": self = .previous
        case "e": self = .done
        case "m": self = .mute
        case "s": self = .pin
        case "o": self = .open
        case "r": self = .refresh
        case "/": self = .search
        default: return nil
        }
    }
}

extension GitHubNotification {
    /// Why GitHub sent it, in a few words.
    var reasonTitle: String {
        switch reason {
        case "assign": GHL("Assigned to you")
        case "author": GHL("You opened it")
        case "comment": GHL("You commented")
        case "mention": GHL("Mentions you")
        case "team_mention": GHL("Mentions your team")
        case "review_requested": GHL("Review requested")
        case "approval_requested": GHL("Approval requested")
        case "state_change": GHL("You changed it")
        case "ci_activity": GHL("Workflow run")
        case "security_alert": GHL("Security alert")
        case "invitation": GHL("Invitation")
        case "manual", "subscribed": GHL("Watching")
        default: GHL("Activity")
        }
    }

    func icon(state: GitHubThreadState?) -> Hugeicon {
        switch kind {
        case .pullRequest: (state?.status ?? .open).icon(isPullRequest: true)
        case .issue: GitHubIcons.issue
        case .release: GitHubIcons.release
        case .discussion: GitHubIcons.discussion
        case .checks: GitHubIcons.checks
        case .security: GitHubIcons.security
        case .commit: GitHubIcons.commit
        case .other: GitHubIcons.other
        }
    }
}
