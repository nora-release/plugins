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

    mutating func record(_ entry: GitHubClearedNotification) {
        cleared.insert(entry, at: 0)
        if cleared.count > Self.keptCleared { cleared.removeLast(cleared.count - Self.keptCleared) }
    }
}
