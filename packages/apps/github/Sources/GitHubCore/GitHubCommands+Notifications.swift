import Foundation

/// The agent's way to the inbox on screen.
public struct GitHubCommandInbox: Sendable {
    /// Told what was marked done, so an inbox on screen drops it.
    let onDone: @Sendable ([String]) async -> Void
    let pause: @Sendable (Duration) async throws -> Void

    public init(onDone: @escaping @Sendable ([String]) async -> Void = { _ in },
                pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.onDone = onDone; self.pause = pause
    }
}

extension GitHubCommands {
    /// GitHub takes them one at a time and Nora waits half a minute for a command.
    static let maximumDone = 30
    private static let donePause = Duration.milliseconds(350)

    func listNotifications(_ arguments: GitHubCommandArguments) async throws -> GitHubValue {
        let page = try arguments.page(), participating = try arguments.flag("participating") ?? false
        try requireNotifications()
        guard let result = try await api.notifications(page: page, participating: participating) else { throw GitHubAPIError.invalidResponse }
        let threads = result.notifications.compactMap { notification in notification.number.map { (repository: notification.repository, number: $0) } }
        // How a thread stands is a help in choosing, not a reason to fail the list.
        let states = threads.isEmpty ? [:] : (try? await api.threadStates(threads)) ?? [:]
        let noise = GitHubNoiseFilter(rules: Set(GitHubNoiseRule.allCases)).matches(result.notifications, states: states)
        var answer: [String: GitHubValue] = ["items": .array(result.notifications.map { notification in
            Self.notificationRow(notification, state: notification.threadKey.flatMap { states[$0] }, noise: noise[notification.id])
        })]
        if page < result.pageCount { answer["nextPage"] = .number(Double(page + 1)) }
        return .object(answer)
    }

    /// Marks each done in turn. When GitHub refuses one, the answer says how far it came.
    func markNotificationsDone(_ arguments: GitHubCommandArguments) async throws -> GitHubValue {
        let ids = try arguments.notificationIDs(maximum: Self.maximumDone)
        try requireNotifications()
        var done: [String] = [], stopped: String?
        for id in ids {
            do {
                if !done.isEmpty { try await inbox?.pause(Self.donePause) }
                try await api.markNotificationDone(id)
                done.append(id)
            } catch is CancellationError { throw CancellationError() } catch {
                if done.isEmpty { throw error }
                stopped = error.localizedDescription
                break
            }
        }
        await inbox?.onDone(done)
        var answer: [String: GitHubValue] = ["done": .array(done.map(GitHubValue.string))]
        answer["stopped"] = stopped.map(GitHubValue.string)
        return .object(answer)
    }

    private func requireNotifications() throws {
        guard api.canReadNotifications else { throw GitHubAPIError.notificationsNotConnected }
    }

    private static func notificationRow(_ notification: GitHubNotification, state: GitHubThreadState?, noise: GitHubNoiseRule?) -> GitHubValue {
        var row: [String: GitHubValue] = [
            "id": .string(notification.id), "repository": .string(notification.repository), "title": .string(notification.title),
            "kind": .string(notification.kind.rawValue), "reason": .string(notification.reason),
            "updated_at": .string(notification.updatedAt.formatted(.iso8601)), "html_url": .string(notification.webURL.absoluteString),
        ]
        row["number"] = notification.number.map { .number(Double($0)) }
        row["state"] = state.map { .string($0.status.rawValue) }
        row["author"] = state.flatMap { $0.author.isEmpty ? nil : .string($0.author) }
        row["noise"] = noise.map { .string($0.rawValue) }
        return .object(row)
    }
}
