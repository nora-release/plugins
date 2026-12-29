import Foundation

/// Where the inbox keeps what GitHub does not: pins, the rules in use, and what was cleared.
@MainActor
public protocol GitHubInboxStorage {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

/// The extension's own preferences on this Mac.
public struct GitHubInboxDefaults: GitHubInboxStorage {
    public nonisolated init() {}
    public func data(for key: String) -> Data? { UserDefaults.standard.data(forKey: "inbox." + key) }
    public func set(_ data: Data?, for key: String) { UserDefaults.standard.set(data, forKey: "inbox." + key) }
}

/// A notification the inbox took off GitHub, kept so the person can look at what went.
public struct GitHubClearedNotification: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let repository: String
    public let title: String
    public let kind: GitHubNotificationKind
    public let number: Int?
    public let url: URL
    /// The rule it matched; nil when the person marked it done themselves.
    public let rule: GitHubNoiseRule?
    public let clearedAt: Date

    init(_ notification: GitHubNotification, rule: GitHubNoiseRule?, clearedAt: Date) {
        id = notification.id
        repository = notification.repository
        title = notification.title
        kind = notification.kind
        number = notification.number
        url = notification.webURL
        self.rule = rule
        self.clearedAt = clearedAt
    }
}

/// What one account's inbox remembers.
struct GitHubInboxMemory: Codable, Equatable {
    static let keptCleared = 500
    var pinned: Set<String> = []
    var rules = Set(GitHubNoiseRule.allCases)
    var clearsAutomatically = false
    /// Whether the person closed the notice about private repositories Nora cannot see.
    var hidesAccessNotice: Bool?
    /// The latest first.
    var cleared: [GitHubClearedNotification] = []
    /// The latest update of each thread that is done, by its id: GitHub lists it on, as one that was read.
    var done: [String: Date]?

    func isDone(_ notification: GitHubNotification) -> Bool { done?[notification.id].map { $0 >= notification.updatedAt } ?? false }

    mutating func record(_ notification: GitHubNotification, rule: GitHubNoiseRule?) {
        done = (done ?? [:]).merging([notification.id: notification.updatedAt]) { max($0, $1) }
        let entry = GitHubClearedNotification(notification, rule: rule, clearedAt: Date())
        cleared.insert(entry, at: 0)
        if cleared.count > Self.keptCleared { cleared.removeLast(cleared.count - Self.keptCleared) }
    }
}
