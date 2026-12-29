import GitHubCore
import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

enum GitHubDetailTab: String, CaseIterable {
    case discussion, commits, checks, files
    var title: String {
        switch self {
        case .discussion: GHL("Conversation")
        case .commits: GHL("Commits")
        case .checks: GHL("Checks")
        case .files: GHL("Files changed")
        }
    }
    var icon: Hugeicon {
        switch self {
        case .discussion: GitHubIcons.discussion
        case .commits: GitHubIcons.commit
        case .checks: GitHubIcons.checks
        case .files: GitHubIcons.files
        }
    }
}

struct GitHubItemDetailView: View {
    @Bindable var service: GitHubService
    let item: GitHubValue
    @Binding var drafts: [String: String]
    @State private var tab = GitHubDetailTab.discussion
    @State private var expandedGroups = Set<String>()
    @State private var conversationGroups: [GitHubConversationGroup] = []

    var body: some View {
        VStack(spacing: 0) {
            GitHubItemHeader(service: service, item: item).padding(.horizontal, 24).padding(.top, 18)
            tabs.padding(.top, 14).padding(.horizontal, 24)
            Group {
                if service.isLoadingDetail {
                    GitHubDetailColumns {
                        GitHubSkeleton(rows: 4, inset: 0)
                    } aside: {
                        GitHubItemAside(item: item, reviews: [])
                    }
                } else if let error = service.detailError {
                    GitHubFailure(message: error) { Task { await service.selectItem(item) } }.padding(24)
                } else {
                    switch tab {
                    case .discussion: discussion
                    case .commits: commitList
                    case .checks: GitHubChecksView(service: service)
                    case .files: GitHubFilesView(service: service)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .task(id: tab) {
            switch tab {
            case .discussion: break
            case .commits: await service.loadAll(.commits)
            case .checks:
                await service.loadAll(.checks); await service.loadAll(.statuses); await service.loadAll(.workflows)
            case .files: await service.loadAll(.files)
            }
        }
        .task(id: conversationInputs) {
            let snapshot = service.sections
            let groups = await Task.detached(priority: .userInitiated) { GitHubConversation.groups(sections: snapshot) }.value
            guard !Task.isCancelled else { return }
            conversationGroups = groups
        }
        .accessibilityIdentifier("github.details")
    }

    private var conversationInputs: [[GitHubValue]] {
        [GitHubSection.comments, .reviews, .reviewComments, .timeline, .commits].map { service.sections[$0]?.items ?? [] }
    }
    private var tabs: some View {
        HStack(spacing: 8) {
            Tabs(
                items: (item.isPullRequest ? GitHubDetailTab.allCases : [.discussion]).map { value in
                    TabsItem(key: value, label: "\(value.title) \(count(value))", icon: value.icon)
                },
                activeKey: $tab, size: .small, variant: .square
            )
            Spacer(minLength: 8)
            if item.isPullRequest { GitHubChangeCount(item: item) }
        }
        .background(alignment: .bottom) { Divider() }
        .accessibilityIdentifier("github.tabs")
    }
    private func count(_ tab: GitHubDetailTab) -> Int {
        switch tab {
        case .discussion: item["comments"].int ?? service.sections[.comments]?.items.count ?? 0
        case .commits: item["commits"].int ?? service.sections[.commits]?.items.count ?? 0
        case .checks: (service.sections[.checks]?.items.count ?? 0) + (service.sections[.statuses]?.items.count ?? 0)
        case .files: item["changed_files"].int ?? service.sections[.files]?.items.count ?? 0
        }
    }
    private var discussion: some View {
        GitHubDetailColumns {
            // Lazy: only the entries in view are laid out, again as each section arrives.
            LazyVStack(alignment: .leading, spacing: 12) {
                GitHubDiscussionCard(value: item, bodyText: item["body"].text, isDescription: true)
                ForEach(conversationGroups) { group in
                    if group.isCollection {
                        commitGroup(group)
                    } else if let entry = group.entries.first {
                        conversationEntry(entry)
                    }
                }
                discussionLoading
                GitHubCommentComposer(service: service, draft: Binding(
                    get: { drafts[item.itemKey] ?? "" },
                    set: { drafts[item.itemKey] = $0 }
                ))
            }
        } aside: {
            GitHubItemAside(item: item, reviews: service.sections[.reviews]?.items ?? [])
        }
    }
    @ViewBuilder private var discussionLoading: some View {
        let names: [GitHubSection] = item.isPullRequest ? [.comments, .reviews, .reviewComments, .timeline] : [.comments, .timeline]
        if names.contains(where: { service.sections[$0]?.loading == true }) {
            GitHubSkeleton(rows: 1).padding(.leading, 40)
        }
        ForEach(names, id: \.self) { name in
            if let error = service.sections[name]?.error {
                GitHubFailure(message: error) { Task { await service.loadSection(name) } }.padding(.leading, 40)
            }
        }
    }
    private func commitGroup(_ group: GitHubConversationGroup) -> some View {
        Accordion(
            items: [AccordionItemType(key: group.id) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(group.entries) { entry in GitHubEventRow(entry: entry) }
                }
            } title: {
                HStack(spacing: 8) {
                    Icon(GitHubIcons.commit, size: 14, color: .textSecondary)
                    Text(group.containsForcePush ? GHL("\(group.entries.count) commit updates") : GHL("\(group.entries.count) commits"))
                    GitHubDate(date: group.entries.last?.date, relative: true)
                }
                .font(.app(size: 12, weight: .medium))
            }],
            value: Binding(get: { expandedGroups.contains(group.id) ? [group.id] : [] }, set: { open in
                if open.isEmpty { expandedGroups.remove(group.id) } else { expandedGroups.insert(group.id) }
            }),
            variant: .outlined, indicatorPlacement: .end
        )
        .padding(.leading, 40)
        .accessibilityIdentifier("github.commits.group.\(group.id)")
    }
    @ViewBuilder private func conversationEntry(_ entry: GitHubConversationEntry) -> some View {
        switch entry.kind {
        case .comment, .review, .codeComment:
            GitHubDiscussionCard(value: entry.value, bodyText: entry.value["body"].text, kind: entry.kind)
        default:
            GitHubEventRow(entry: entry).padding(.leading, 40)
        }
    }
    private var commitList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if service.sections[.commits]?.loading == true && service.sections[.commits]?.items.isEmpty != false { GitHubSkeleton(rows: 5) }
                ForEach(service.sections[.commits]?.items ?? [], id: \.id) { value in
                    HStack(alignment: .top, spacing: 10) {
                        GitHubAvatar(person: value.person, size: 25)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(value.commitTitle).font(.app(size: 13, weight: .medium)).textSelection(.enabled)
                            Text(value.person.login).font(.app(size: 11)).foregroundStyle(.textSecondary)
                        }
                        Spacer(minLength: 12)
                        Text(value.shortSHA).font(.app(size: 11, design: .monospaced)).foregroundStyle(.textSecondary)
                        GitHubDate(date: value.eventDate)
                    }.padding(14)
                    Divider()
                }
                GitHubSectionError(service: service, section: .commits)
            }.padding(24)
        }
    }
}

/// What is open: the title, number, state, and who proposes what, above the tabs.
private struct GitHubItemHeader: View {
    @Bindable var service: GitHubService
    let item: GitHubValue

    private var summary: String {
        let login = item.person.login
        let base = item["base"]["ref"].text
        let head = item["head"]["ref"].text
        if item.isPullRequest, !base.isEmpty, !head.isEmpty {
            if item.status == .merged { return GHL("\(login) merged into \(base) from \(head)") }
            return GHL("\(login) wants to merge into \(base) from \(head)")
        }
        guard let date = item["created_at"].date else { return login }
        return GHL("\(login) opened this \(GitHubDateText.relative(date))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                (Text(item.title) + Text(verbatim: "  #\(item["number"].int ?? 0)").foregroundStyle(.textSecondary))
                    .font(.app(size: 18, weight: .semibold))
                    .lineLimit(2).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let url = URL(string: item["html_url"].text), url.scheme == "https" {
                    GitHubIconButton(icon: .linkSquare02, title: GHL("Open on GitHub")) { Task { try? await service.openURL(url) } }
                    .accessibilityIdentifier("github.details.openOnGitHub")
                }
            }
            HStack(spacing: 8) {
                GitHubStatePill(item: item)
                GitHubAvatar(person: item.person, size: 18)
                Text(summary).font(.app(size: 12)).foregroundStyle(.textSecondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("github.details.header")
    }
}

private struct GitHubDetailColumns<Content: View, Aside: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let aside: Aside

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                HStack(alignment: .top, spacing: 24) {
                    content.frame(maxWidth: .infinity, alignment: .leading)
                    if geometry.size.width >= 820 { aside.frame(width: 210) }
                }
                .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

struct GitHubSectionError: View {
    @Bindable var service: GitHubService
    let section: GitHubSection
    var body: some View {
        if let error = service.sections[section]?.error {
            GitHubFailure(message: error) { Task { await service.loadAll(section) } }.padding(.top, 12)
        }
    }
}

private struct GitHubItemAside: View {
    let item: GitHubValue
    let reviews: [GitHubValue]
    private var reviewers: [GitHubReviewer] { GitHubReviewers.latest(reviews: reviews, requested: item["requested_reviewers"].array) }
    private var assignees: [GitHubValue] {
        if !item["assignees"].isNull { return item["assignees"].array }
        return item["assignee"].isNull ? [] : [item["assignee"]]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                caption(GHL("Reviewers"))
                if reviewers.isEmpty && item["requested_teams"].array.isEmpty { empty(GHL("No reviewers")) }
                ForEach(reviewers) { reviewer in
                    HStack(spacing: 7) {
                        GitHubAvatar(person: reviewer.person, size: 18)
                        Text(reviewer.person.login).font(.app(size: 12)).lineLimit(1)
                        Spacer(minLength: 3)
                        let mark = mark(of: reviewer)
                        Icon(mark.icon, size: 14, color: mark.color).tooltip(mark.title)
                    }
                }
                ForEach(item["requested_teams"].array, id: \.id) { team in
                    HStack(spacing: 7) {
                        Icon(.userMultiple, size: 14, color: .textSecondary).frame(width: 18)
                        Text(team["name"].string ?? team["slug"].text).font(.app(size: 12))
                    }
                }
            }
            Divider()
            people(GHL("Assignees"), values: assignees, empty: GHL("No assignees"))
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                caption(GHL("Labels"))
                if item["labels"].array.isEmpty { empty(GHL("No labels")) }
                Flexbox(horizontal: true, gap: 5, wrap: .wrap) {
                    ForEach(item["labels"].array, id: \.self) { label in
                        Tag(label["name"].string ?? label.text, color: color(of: label), variant: .solid, size: .small, shape: .round)
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                caption(GHL("Milestone"))
                if item["milestone"]["title"].text.isEmpty { empty(GHL("No milestone")) }
                else { Text(item["milestone"]["title"].text).font(.app(size: 12)) }
            }
        }
    }
    private func caption(_ title: String) -> some View { Text(title).font(.app(size: 11, weight: .medium)).foregroundStyle(.textSecondary) }
    private func empty(_ title: String) -> some View { Text(title).font(.app(size: 11)).foregroundStyle(.textTertiary) }
    private func people(_ title: String, values: [GitHubValue], empty placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            caption(title)
            if values.isEmpty { empty(placeholder) }
            ForEach(values, id: \.id) { person in
                HStack(spacing: 7) { GitHubAvatar(person: person, size: 18); Text(person.login).font(.app(size: 12)).lineLimit(1) }
            }
        }
    }
    private func mark(of reviewer: GitHubReviewer) -> (icon: Hugeicon, color: Color, title: String) {
        switch reviewer.state {
        case "APPROVED": (.checkmarkCircle02, .hueGreen, GHL("Approved"))
        case "CHANGES_REQUESTED": (.alertCircle, .hueOrange, GHL("Changes requested"))
        case "DISMISSED": (.minusSignCircle, .textSecondary, GHL("Dismissed"))
        case "COMMENTED": (GitHubIcons.discussion, .textSecondary, GHL("Reviewed"))
        default: (.clock01, .textTertiary, GHL("Pending review"))
        }
    }
    /// A label's colour is the repository's own.
    private func color(of label: GitHubValue) -> TagColor? {
        guard let number = UInt32(label["color"].text, radix: 16) else { return nil }
        return .custom(Color(red: Double((number >> 16) & 255) / 255, green: Double((number >> 8) & 255) / 255, blue: Double(number & 255) / 255))
    }
}
