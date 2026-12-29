import Foundation

/// What a notification is about.
public enum GitHubNotificationKind: String, Codable, Sendable, CaseIterable {
    case pullRequest, issue, release, discussion, checks, security, commit, other

    init(subjectType: String) {
        self = switch subjectType {
        case "PullRequest": .pullRequest
        case "Issue": .issue
        case "Release": .release
        case "Discussion": .discussion
        case "CheckSuite", "WorkflowRun": .checks
        case "RepositoryDependabotAlertsThread", "RepositoryVulnerabilityAlert", "RepositoryAdvisory": .security
        case "Commit": .commit
        default: .other
        }
    }
}

/// One thread of the person's GitHub notifications.
public struct GitHubNotification: Identifiable, Hashable, Sendable {
    /// Why GitHub sends a notification when it is meant for the person, not for everyone watching.
    static let participatingReasons: Set<String> = [
        "assign", "author", "comment", "mention", "team_mention", "review_requested", "approval_requested",
    ]

    public let id: String
    public let repository: String
    public let title: String
    public let kind: GitHubNotificationKind
    public let reason: String
    public let updatedAt: Date
    /// Whether something happened that the person has not seen on GitHub. One that is done counts as read.
    public let isUnread: Bool
    /// When the person last read the thread; nil for one they never opened.
    public let lastReadAt: Date?
    /// The issue's or pull request's number.
    public let number: Int?
    /// Whether a comment caused it, rather than a push or a change of state.
    public let hasComment: Bool
    public let isPrivate: Bool
    private let subjectPath: String

    /// Nil when GitHub's row lacks what it takes to show or to clear the thread.
    public init?(_ value: GitHubValue) {
        let repository = value["repository"]["full_name"].text, subject = value["subject"]
        guard let id = value["id"].string, !id.isEmpty, id.utf8.count <= 32, id.utf8.allSatisfy({ (48...57).contains($0) }),
              GitHubAPI.isValidRepository(repository), let updatedAt = value["updated_at"].date else { return nil }
        self.id = id
        self.repository = repository
        self.updatedAt = updatedAt
        title = subject["title"].text
        kind = GitHubNotificationKind(subjectType: subject["type"].text)
        reason = value["reason"].text
        isUnread = value["unread"].bool ?? true
        lastReadAt = value["last_read_at"].date
        hasComment = !subject["latest_comment_url"].isNull
        isPrivate = value["repository"]["private"].bool == true
        let path = subject["url"].string.flatMap(URL.init(string:))?.path ?? ""
        subjectPath = path
        number = kind == .pullRequest || kind == .issue ? path.split(separator: "/").last.flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil } : nil
    }

    public var isParticipating: Bool { Self.participatingReasons.contains(reason) }

    /// The issue or pull request it is about, the same for every notification of that thread.
    public var threadKey: String? { number.map { Self.threadKey(repository: repository, number: $0) } }

    static func threadKey(repository: String, number: Int) -> String { "\(repository.lowercased())#\(number)" }

    /// The page on github.com closest to what it is about. GitHub gives no address for some kinds.
    public var webURL: URL {
        let page = switch kind {
        case .pullRequest: number.map { "/pull/\($0)" } ?? "/pulls"
        case .issue: number.map { "/issues/\($0)" } ?? "/issues"
        case .release: "/releases"
        case .discussion: "/discussions"
        case .checks: "/actions"
        case .security: "/security"
        case .commit: subjectPath.split(separator: "/").last.map(String.init).flatMap { GitHubService.isSHA($0) ? "/commit/\($0)" : nil } ?? "/commits"
        case .other: ""
        }
        return URL(string: "https://github.com/\(repository)\(page)")!
    }

    /// The issue or pull request as the details view opens it; nil for everything else.
    public func item(state: GitHubThreadState?) -> GitHubValue? {
        guard let number else { return nil }
        var item: [String: GitHubValue] = [
            "number": .number(Double(number)), "title": .string(title), "html_url": .string(webURL.absoluteString),
            "repository": .object(["full_name": .string(repository)]),
            "state": .string(state?.isFinished == true ? "closed" : "open"),
        ]
        if kind == .pullRequest {
            item["pull_request"] = .object([:])
            item["draft"] = .bool(state?.status == .draft)
            if state?.status == .merged { item["merged"] = .bool(true) }
        }
        return .object(item)
    }
}

/// How an issue or pull request stands now, which its notification does not say.
public struct GitHubThreadState: Hashable, Sendable {
    public enum Status: String, Sendable { case open, draft, closed, merged }
    public let status: Status
    public let author: String
    public let isBot: Bool

    public init(status: Status, author: String = "", isBot: Bool = false) {
        self.status = status; self.author = author; self.isBot = isBot
    }

    init?(_ value: GitHubValue) {
        switch value["state"].text {
        case "OPEN": status = value["isDraft"].bool == true ? .draft : .open
        case "CLOSED": status = .closed
        case "MERGED": status = .merged
        default: return nil
        }
        author = value["author"]["login"].text
        isBot = value["author"]["__typename"].text == "Bot"
    }

    public var isFinished: Bool { status == .closed || status == .merged }
}
