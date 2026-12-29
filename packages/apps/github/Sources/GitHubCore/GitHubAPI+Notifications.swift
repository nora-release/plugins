import Foundation

public struct GitHubNotificationPage: Sendable {
    public let notifications: [GitHubNotification]
    /// How many pages GitHub has in all.
    public let pageCount: Int
    /// What to send back to be told whether anything changed since.
    public let lastModified: String?
    /// How long GitHub asks to wait before looking again.
    public let pollInterval: TimeInterval
}

extension GitHubAPI {
    static let notificationsPerPage = 50
    private static let threadsPerQuery = 80
    private static let queriesAtOnce = 3

    /// A page of the unread notifications, the newest first, or of all of them, which GitHub keeps for some
    /// months; nil when nothing changed since `modifiedSince`.
    public func notifications(page: Int = 1, all: Bool = false, participating: Bool = false, modifiedSince: String? = nil) async throws -> GitHubNotificationPage? {
        guard (1...200).contains(page) else { throw GitHubAPIError.invalidPage }
        let path = "/notifications?per_page=\(Self.notificationsPerPage)&page=\(page)" + (all ? "&all=true" : "") + (participating ? "&participating=true" : "")
        let result: GitHubResult
        do {
            result = try await request(path: path, expectedStatuses: [200, 304], headers: modifiedSince.map { ["If-Modified-Since": $0] } ?? [:])
        } catch GitHubAPIError.forbidden, GitHubAPIError.notFound {
            // GitHub shows them to an OAuth app and to a classic token with the scope for them, and to no other token.
            throw GitHubAPIError.notificationsNotConnected
        }
        if result.status == 304 { return nil }
        guard case .array(let rows) = result.data else { throw GitHubAPIError.invalidResponse }
        return GitHubNotificationPage(notifications: rows.compactMap(GitHubNotification.init), pageCount: max(page, Self.lastPage(result) ?? page),
                                      lastModified: result.headers["last-modified"],
                                      pollInterval: max(60, result.headers["x-poll-interval"].flatMap(TimeInterval.init) ?? 60))
    }

    /// One thread, read or not; nil when GitHub no longer has it.
    public func notification(_ id: String) async throws -> GitHubNotification? {
        let result = try await request(path: try threadPath(id), expectedStatuses: [200, 404])
        return result.status == 404 ? nil : GitHubNotification(result.data)
    }

    /// Takes a thread out of the inbox for good. One that is already gone counts as done.
    public func markNotificationDone(_ id: String) async throws {
        _ = try await request(path: try threadPath(id), method: "DELETE", expectedStatuses: [204, 205, 404])
    }

    /// Stops every further notification of a thread.
    public func muteNotificationThread(_ id: String) async throws {
        _ = try await request(path: try threadPath(id) + "/subscription", method: "PUT", body: .object(["ignored": .bool(true)]))
    }

    /// How the issues and pull requests stand now, by thread key. One this connection cannot see is left out.
    public func threadStates(_ threads: [(repository: String, number: Int)]) async throws -> [String: GitHubThreadState] {
        let threads = threads.filter { Self.isValidRepository($0.repository) && $0.number > 0 }
        var batches = stride(from: 0, to: threads.count, by: Self.threadsPerQuery)
            .map { Array(threads[$0 ..< min($0 + Self.threadsPerQuery, threads.count)]) }[...]
        return try await withThrowingTaskGroup(of: [String: GitHubThreadState].self) { group in
            for batch in batches.prefix(Self.queriesAtOnce) { group.addTask { try await threadStatesBatch(batch) } }
            batches = batches.dropFirst(Self.queriesAtOnce)
            var states: [String: GitHubThreadState] = [:]
            for try await found in group {
                states.merge(found) { $1 }
                if let batch = batches.popFirst() { group.addTask { try await threadStatesBatch(batch) } }
            }
            return states
        }
    }

    private func threadStatesBatch(_ threads: [(repository: String, number: Int)]) async throws -> [String: GitHubThreadState] {
        let repositories = Dictionary(grouping: threads) { $0.repository.lowercased() }.sorted { $0.key < $1.key }
        // Names are checked against GitHub's own rules above, so none can leave its quotes.
        let fields = repositories.enumerated().map { index, entry in
            let parts = entry.key.split(separator: "/")
            let numbers = Set(entry.value.map(\.number)).sorted().map { "n\($0): issueOrPullRequest(number: \($0)) { ...thread }" }
            return "r\(index): repository(owner: \"\(parts[0])\", name: \"\(parts[1])\") { \(numbers.joined(separator: " ")) }"
        }
        let query = "query NoraInboxThreads { \(fields.joined(separator: " ")) } fragment thread on IssueOrPullRequest { "
            + "... on Issue { state author { __typename login } } ... on PullRequest { state isDraft author { __typename login } } }"
        // GitHub answers what it can and lists the rest under `errors`, such as a repository this connection cannot see.
        let data = try await request(path: "/graphql", method: "POST", body: .object(["query": .string(query)])).data["data"]
        guard case .object = data else { throw GitHubAPIError.invalidResponse }
        var states: [String: GitHubThreadState] = [:]
        for (index, entry) in repositories.enumerated() {
            for (number, value) in data["r\(index)"].object {
                states[entry.key + "#" + number.dropFirst()] = GitHubThreadState(value)
            }
        }
        return states
    }

    private func threadPath(_ id: String) throws -> String {
        guard !id.isEmpty, id.utf8.count <= 32, id.utf8.allSatisfy({ (48...57).contains($0) }) else { throw GitHubAPIError.invalidResponse }
        return "/notifications/threads/" + id
    }

    private static func lastPage(_ result: GitHubResult) -> Int? {
        guard let link = result.headers["link"] else { return nil }
        let last = link.split(separator: ",").first { $0.contains("rel=\"last\"") }
        return last?.firstMatch(of: #/[?&]page=(\d+)/#).flatMap { Int($0.1) }
    }
}
