import AppKit
import SwiftUI
import Testing
@testable import GitHubCore
@testable import GitHubUI

@MainActor
struct GitHubInboxModelTests {
    @Test func pinnedComeFirstThenTheRepositoryWithTheNewest() throws {
        let rows = try [row(1, "org/old"), row(4, "org/new"), row(2, "Org/New"), row(3, "org/old")].map { try #require($0) }
        let groups = GitHubInboxGroup.groups(rows, isPinned: { $0 == "1" })
        #expect(groups.map(\.repository) == [nil, "org/new", "org/old"])
        #expect(groups.map { $0.notifications.map(\.id) } == [["1"], ["4", "2"], ["3"]])
    }

    @Test func aRepositoryShowsItsOwnersPicture() {
        #expect(GitHubRepositoryOwnerAvatar(repository: "vue-hooks-form/vue-hooks-form").url?.absoluteString == "https://avatars.githubusercontent.com/vue-hooks-form?s=96")
        #expect(GitHubRepositoryOwnerAvatar(repository: "bad owner/x").url == nil)
    }

    @Test func filtersCountWithoutTheNoise() async {
        let model = await Self.model()
        #expect(model.counts[.all] == 4)
        #expect(model.counts[.pullRequests] == 2 && model.counts[.issues] == 1 && model.counts[.other] == 1 && model.counts[.participating] == 1)
        model.showsNoise = true
        #expect(model.counts[.all] == 5)
        model.query = "#3"
        #expect(model.groups.flatMap(\.notifications).map(\.id) == ["3"])
    }

    @Test func keysMoveThroughTheListAndStayInIt() async {
        let model = await Self.model()
        model.perform(.next)
        #expect(model.selection == "5")
        model.move(-1)
        #expect(model.selection == "5")
        for _ in 0 ..< 9 { model.perform(.next) }
        #expect(model.selection == "2")
        #expect(GitHubInboxKey(characters: "J") == .next && GitHubInboxKey(characters: "x") == nil)
    }

    @Test func doneGoesOnWithTheNextOne() async {
        let model = await Self.model()
        model.selection = "5"
        await model.markDone("5")
        #expect(model.selection == "4")
        await model.markDone("2")
        #expect(model.selection == "4")
        await model.markDone("3")
        await model.markDone("4")
        #expect(model.selection == nil && model.groups.isEmpty)
    }

    /// Five notifications in one repository: a pull request, a review request, an issue, a release, and a
    /// workflow run, which is noise.
    static func model() async -> GitHubInboxModel {
        let rows = [
            Self.value(5, type: "PullRequest", path: "pulls/5"), Self.value(4, type: "PullRequest", path: "pulls/4", reason: "review_requested"),
            Self.value(3, type: "Issue", path: "issues/3"), Self.value(2, type: "Release", path: "releases/2"),
            Self.value(1, type: "CheckSuite", path: nil, reason: "ci_activity"),
        ]
        let list = String(decoding: try! JSONEncoder().encode(GitHubValue.array(rows)), as: UTF8.self)
        let service = GitHubService(request: { method, parameters in
            if method == "credentials.get" { return .string(#"{"token":"ghp_test"}"#) }
            let path = URL(string: parameters["url"].text)?.path ?? ""
            let body = switch path {
            case "/user": #"{"login":"me"}"#
            case "/notifications": list
            case "/graphql": #"{"data":{}}"#
            default: "[]"
            }
            let gone = path.hasPrefix("/notifications/threads/")
            return .object(["status": .number(gone ? 204 : 200), "headers": .object([:]), "bodyText": .string(gone ? "" : body)])
        }, inbox: GitHubInbox(storage: EmptyInboxStorage()))
        await service.restore()
        await service.inbox.activate()
        return GitHubInboxModel(service: service)
    }

    private func row(_ id: Int, _ repository: String) -> GitHubNotification? { GitHubNotification(Self.value(id, repository: repository, type: "Issue", path: "issues/\(id)")) }

    private nonisolated static func value(_ id: Int, repository: String = "org/repo", type: String, path: String?, reason: String = "subscribed") -> GitHubValue {
        .object([
            "id": .string(String(id)), "reason": .string(reason),
            "updated_at": .string(Date(timeIntervalSince1970: 1_790_000_000 + Double(id) * 60).formatted(.iso8601)),
            "repository": .object(["full_name": .string(repository)]),
            "subject": .object(["type": .string(type), "title": .string("Change \(id)"), "url": path.map { .string("https://api.github.com/repos/\(repository)/" + $0) } ?? .null]),
        ])
    }
}

private struct EmptyInboxStorage: GitHubInboxStorage {
    nonisolated init() {}
    func data(for key: String) -> Data? { nil }
    func set(_ data: Data?, for key: String) {}
}
