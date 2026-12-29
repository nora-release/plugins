import Foundation
import Testing
@testable import GitHubCore

@Suite("Notifications and the noise among them")
struct GitHubNotificationTests {
    @Test("A notification leads to what it is about", arguments: [
        ("PullRequest", "pulls/12", "https://github.com/org/repo/pull/12", 12),
        ("Issue", "issues/7", "https://github.com/org/repo/issues/7", 7),
        ("Release", "releases/991", "https://github.com/org/repo/releases", nil),
        ("CheckSuite", nil, "https://github.com/org/repo/actions", nil),
        ("RepositoryDependabotAlertsThread", nil, "https://github.com/org/repo/security", nil),
        ("SomethingNew", nil, "https://github.com/org/repo", nil),
    ] as [(String, String?, String, Int?)])
    func destination(type: String, path: String?, page: String, number: Int?) throws {
        let notification = try #require(GitHubNotification(.notification(1, type: type, path: path)))
        #expect(notification.webURL.absoluteString == page)
        #expect(notification.number == number)
        #expect(notification.threadKey == number.map { "org/repo#\($0)" })
        #expect((notification.item(state: nil) == nil) == (number == nil))
    }

    @Test("A row that cannot be shown or cleared is left out")
    func malformed() {
        #expect(GitHubNotification(GitHubValue.notification(1).setting("id", .string("../threads"))) == nil)
        #expect(GitHubNotification(GitHubValue.notification(1, repository: "org")) == nil)
        #expect(GitHubNotification(.object([:])) == nil)
    }

    @Test("Each rule finds its own noise and nothing the person takes part in")
    func rules() throws {
        let rows: [(GitHubValue, GitHubNoiseRule?)] = [
            (.notification(1, type: "CheckSuite", path: nil, reason: "ci_activity"), .checks),
            (.notification(2, type: "CheckSuite", path: nil, reason: "approval_requested"), nil),
            (.notification(3, path: "pulls/3"), .finished),
            (.notification(4, path: "pulls/3", reason: "mention"), nil),
            (.notification(5, path: "pulls/5"), .dependencyBots),
            (.notification(6, path: "pulls/5", reason: "review_requested"), nil),
            (.notification(7, path: "pulls/7", title: "chore(deps): update vite to v9"), .dependencyBots),
            (.notification(8, path: "pulls/8", lastRead: true), .pushes),
            (.notification(9, path: "pulls/8", lastRead: true, comment: true), nil),
            (.notification(10, path: "pulls/8"), nil),
            (.notification(11, type: "Issue", path: "issues/11"), nil),
        ]
        let states: [String: GitHubThreadState] = [
            "org/repo#3": .init(status: .merged), "org/repo#5": .init(status: .open, author: "dependabot", isBot: true), "org/repo#8": .init(status: .open),
        ]
        let notifications = try rows.map { try #require(GitHubNotification($0.0)) }
        let found = GitHubNoiseFilter(rules: Set(GitHubNoiseRule.allCases)).matches(notifications, states: states)
        for (notification, row) in zip(notifications, rows) { #expect(found[notification.id] == row.1, "\(notification.id)") }
        #expect(GitHubNoiseFilter(rules: []).matches(notifications, states: states).isEmpty)
    }

    @Test("Only a release with a newer one of the same package is old news")
    func releases() throws {
        let titles = ["v1.10.0", "v1.9.2", "v2.0.0-beta.1", "@org/ui@1.0.0", "@org/core@3.1.0", "@org/core@3.0.0", "The winter release", "v1.10.0-rc.1"]
        let notifications = try titles.enumerated().map { index, title in
            try #require(GitHubNotification(.notification(index, type: "Release", path: "releases/\(index)", title: title)))
        }
        let found = GitHubNoiseFilter(rules: [.olderReleases]).matches(notifications, states: [:])
        #expect(Set(found.keys) == ["1", "5", "7"])
    }
}

@Suite("The inbox") @MainActor
struct GitHubInboxTests {
    @Test("An account signed in through the GitHub App needs a token of its own")
    func needsToken() async {
        let host = InboxHost()
        let model = await signedIn(host)
        await model.inbox.activate()
        #expect(model.inbox.access == .needsToken && model.inbox.error == nil)
        #expect(await host.count("/notifications") == 0)
    }

    @Test("An account signed in with a classic token needs no other")
    func classicSignIn() async {
        let model = await signedIn(InboxHost(connection: "ghp_main"))
        await model.inbox.activate()
        #expect(model.inbox.access == .granted)
        #expect(model.inbox.notifications.count == 2)
    }

    @Test("A token is kept only when it can read this account's notifications", arguments: [
        ("github_pat_x", nil), ("ghp_other", "someone"), ("ghp_noscope", nil),
    ] as [(String, String?)])
    func refusedToken(token: String, owner: String?) async {
        let host = InboxHost()
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.connect(token: token)
        #expect(model.inbox.access == .needsToken)
        #expect(model.inbox.error != nil)
        if let owner { #expect(model.inbox.error?.contains(owner) == true) }
        #expect(await host.credentials["notifications"] == nil)
    }

    @Test("Connecting reads every page and how each thread stands")
    func connect() async {
        let host = InboxHost()
        await host.fill(120)
        await host.setState(3, "MERGED")
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.connect(token: " ghp_inbox\n")
        #expect(model.inbox.access == .granted && model.inbox.error == nil)
        #expect(model.inbox.notifications.count == 120)
        #expect(model.inbox.notifications.first?.id == "120")
        #expect(model.inbox.noise == ["3": .finished])
        #expect(await host.credentials["notifications"]?.contains("ghp_inbox") == true)
        #expect(await host.count("/graphql") == 2)
    }

    @Test("Looking again asks only what changed, and adds what is new")
    func poll() async {
        let host = InboxHost(connection: "ghp_main")
        await host.fill(120)
        let model = await signedIn(host)
        await model.inbox.activate()
        let before = await host.count("/notifications")
        await model.inbox.poll()
        #expect(await host.count("/notifications") == before + 1)
        #expect(model.inbox.notifications.count == 120)
        await host.fill(121)
        await model.inbox.poll()
        #expect(await host.count("/notifications") == before + 2)
        #expect(model.inbox.notifications.count == 121 && model.inbox.notifications.first?.id == "121")
    }

    @Test("Done takes a thread off GitHub, and puts it back when GitHub refuses")
    func markDone() async {
        let host = InboxHost(connection: "ghp_main")
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.markDone("1")
        #expect(await host.removed == ["1"])
        #expect(model.inbox.notifications.map(\.id) == ["2"])
        #expect(model.inbox.cleared.map(\.id) == ["1"] && model.inbox.cleared.first?.rule == nil)
        await host.refuse("2", status: 500)
        await model.inbox.markDone("2")
        #expect(model.inbox.notifications.map(\.id) == ["2"])
        #expect(model.inbox.error != nil)
        #expect(model.inbox.cleared.count == 1)
    }

    @Test("What was just cleared stays gone while GitHub still lists it, and returns with news")
    func lateList() async {
        let host = InboxHost(connection: "ghp_main")
        await host.keepListingRemoved()
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.markDone("1")
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["2"])
        await host.touch(1)
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["1", "2"])
    }

    @Test("What was read stays while it is open, until it is done here or over")
    func openStays() async {
        let host = InboxHost(connection: "ghp_main"), storage = InboxMemoryStorage()
        await host.fill(4)
        await host.setState(3, "MERGED")
        for id in 1 ... 3 { await host.read(id) }
        let model = await signedIn(host, storage: storage)
        await model.inbox.activate()
        #expect(model.inbox.notifications.map(\.id) == ["4", "2", "1"])
        #expect(model.inbox.notifications.map(\.isUnread) == [true, false, false])
        #expect(model.inbox.noise.isEmpty)
        // Merged on github.com, which changes nothing in its notification; the details may still show it.
        await host.setState(2, "MERGED")
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["4", "1"] && model.inbox.thread("2") != nil)
        await model.inbox.markDone("1")
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["4"] && model.inbox.thread("1") == nil)

        let later = await signedIn(host, storage: storage)
        await later.inbox.activate()
        #expect(later.inbox.notifications.map(\.id) == ["4"])
        await host.touch(1)
        await later.inbox.refresh()
        #expect(later.inbox.notifications.map(\.id) == ["1", "4"])
    }

    @Test("The first page shows what is open in it while GitHub is still at the others")
    func firstPage() async {
        let host = InboxHost(connection: "ghp_main")
        await host.fill(120)
        for id in [120, 60, 5] { await host.setState(id, "MERGED") }
        await host.read(119)
        await host.read(60)
        await host.holdLaterPages(true)
        let model = await signedIn(host), reading = Task { await model.inbox.activate() }
        for _ in 0 ..< 2000 where model.inbox.notifications.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(model.inbox.isLoading && model.inbox.notifications.count == 50)
        #expect(model.inbox.noise == ["120": .finished] && model.inbox.notifications[1].isUnread == false)
        await host.holdLaterPages(false)
        // The rest takes its place once it is known what is over in it.
        while model.inbox.isLoading {
            let listed = model.inbox.notifications.count
            #expect(listed == 50 || listed == 119 && model.inbox.noise["5"] == .finished)
            await Task.yield()
        }
        await reading.value
        #expect(model.inbox.notifications.count == 119 && Set(model.inbox.noise.keys) == ["120", "5"])
    }

    @Test("What the agent marked done before the list was read is not in it")
    func doneByTheAgent() async {
        let host = InboxHost(connection: "ghp_main")
        await host.read(1)
        let model = await signedIn(host)
        await model.inbox.activate()
        model.inbox.forget(["1", "9"])
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["2"])
    }

    @Test("A pinned thread stays once it is read on GitHub, until it is done here")
    func pinnedStays() async {
        let host = InboxHost(connection: "ghp_main"), storage = InboxMemoryStorage()
        await host.setState(1, "MERGED")
        await host.setState(2, "MERGED")
        let model = await signedIn(host, storage: storage)
        await model.inbox.activate()
        model.inbox.togglePin("1")
        await host.read(1)
        await host.read(2)
        await model.inbox.refresh()
        #expect(model.inbox.notifications.map(\.id) == ["1"] && model.inbox.isPinned("1"))
        await host.refuse("1", status: 500)
        await model.inbox.markDone("1")
        #expect(model.inbox.isPinned("1"))
        await host.refuse("1", status: nil)
        await model.inbox.markDone("1")
        #expect(model.inbox.notifications.isEmpty && !model.inbox.isPinned("1"))
        let later = await signedIn(host, storage: storage)
        await later.inbox.activate()
        #expect(later.inbox.notifications.isEmpty)
    }

    @Test("Muting stops the thread before taking it off")
    func mute() async {
        let host = InboxHost(connection: "ghp_main")
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.mute("1")
        #expect(await host.muted == ["1"])
        #expect(await host.removed == ["1"])
    }

    @Test("Noise only leaves GitHub once cleared, and a pinned one never does")
    func clear() async {
        let host = InboxHost(connection: "ghp_main")
        await host.fill(6)
        for number in 1 ... 4 { await host.setState(number, "CLOSED") }
        let model = await signedIn(host)
        await model.inbox.activate()
        #expect(model.inbox.noise.count == 4)
        #expect(await host.removed.isEmpty)
        model.inbox.togglePin("2")
        #expect(Set(model.inbox.noise.keys) == ["1", "3", "4"])
        model.inbox.clear(model.inbox.noisy)
        await finished(model.inbox)
        #expect(await host.removed == ["4", "3", "1"])
        #expect(model.inbox.notifications.map(\.id) == ["6", "5", "2"])
        #expect(model.inbox.cleared.allSatisfy { $0.rule == .finished })
    }

    @Test("Private repositories neither token sees are named, until the inbox's token may read them")
    func hiddenRepositories() async {
        let host = InboxHost(), storage = InboxMemoryStorage()
        await host.setState(1, "MERGED")
        await host.hidePrivateRepository()
        let model = await signedIn(host, storage: storage)
        await model.inbox.activate()
        await model.inbox.connect(token: "ghp_inbox")
        #expect(model.inbox.hiddenRepositories == ["org/repo"] && model.inbox.showsAccessNotice)
        #expect(model.inbox.noise.isEmpty)
        #expect(await model.canRead(repository: "org/repo") == false)
        await host.addRepoScope()
        #expect(await model.canRead(repository: "org/repo"))
        await model.inbox.readMissingStates()
        #expect(model.inbox.hiddenRepositories.isEmpty && model.inbox.noise == ["1": .finished])
    }

    @Test("Closing the notice about private repositories keeps it closed")
    func closedNotice() async {
        let host = InboxHost(), storage = InboxMemoryStorage()
        await host.hidePrivateRepository()
        let first = await signedIn(host, storage: storage)
        await first.inbox.activate()
        await first.inbox.connect(token: "ghp_inbox")
        first.inbox.hideAccessNotice()
        let second = await signedIn(host, storage: storage)
        await second.inbox.activate()
        #expect(!second.inbox.hiddenRepositories.isEmpty && !second.inbox.showsAccessNotice)
    }

    @Test("What an earlier version remembered is still read")
    func earlierMemory() throws {
        let saved = Data(#"{"pinned":["7"],"rules":["checks"],"clearsAutomatically":true,"cleared":[]}"#.utf8)
        let memory = try JSONDecoder().decode(GitHubInboxMemory.self, from: saved)
        #expect(memory.pinned == ["7"] && memory.rules == [.checks] && memory.clearsAutomatically)
    }

    @Test("A connection that drops while looking for news says nothing, and one that drops on request does")
    func droppedConnection() async {
        let host = InboxHost(connection: "ghp_main")
        let model = await signedIn(host)
        await model.inbox.activate()
        await host.drop(3)
        await model.inbox.poll()
        #expect(model.inbox.error == nil && model.inbox.notifications.count == 2)
        await host.drop(3)
        await model.inbox.refresh()
        #expect(model.inbox.error == GitHubAPIError.networkUnavailable.localizedDescription)
        await model.inbox.poll()
        #expect(model.inbox.error == nil)
    }

    @Test("A pull request merged here is shown as merged at once")
    func merged() async {
        let model = await signedIn(InboxHost(connection: "ghp_main"))
        await model.inbox.activate()
        #expect(model.inbox.noise.isEmpty)
        model.inbox.markMerged(repository: "Org/Repo", number: 2)
        #expect(model.inbox.states["org/repo#2"] == GitHubThreadState(status: .merged, author: "mia"))
        #expect(model.inbox.noise == ["2": .finished])
    }

    @Test("Clearing stops where GitHub's limit is reached, and keeps the rest")
    func rateLimit() async {
        let host = InboxHost(connection: "ghp_main")
        await host.fill(4)
        await host.refuse("2", status: 429)
        let model = await signedIn(host)
        await model.inbox.activate()
        model.inbox.clear(model.inbox.notifications)
        await finished(model.inbox)
        #expect(await host.removed == ["4", "3"])
        #expect(model.inbox.notifications.map(\.id) == ["2", "1"])
        #expect(model.inbox.error == GitHubAPIError.rateLimited(retryAt: nil).localizedDescription)
    }

    @Test("A turned off rule, pins and automatic clearing are kept for the account")
    func memory() async {
        let storage = InboxMemoryStorage(), host = InboxHost(connection: "ghp_main")
        await host.setState(1, "CLOSED")
        let first = await signedIn(host, storage: storage)
        await first.inbox.activate()
        #expect(first.inbox.noise == ["1": .finished])
        first.inbox.setRule(.finished, enabled: false)
        first.inbox.togglePin("2")
        #expect(first.inbox.noise.isEmpty)
        let second = await signedIn(host, storage: storage)
        await second.inbox.activate()
        #expect(second.inbox.noise.isEmpty && second.inbox.isPinned("2"))
        #expect(await host.removed.isEmpty)
        second.inbox.setRule(.finished, enabled: true)
        second.inbox.setClearsAutomatically(true)
        await second.inbox.refresh()
        await finished(second.inbox)
        #expect(await host.removed == ["1"])
    }

    @Test("Disconnecting the account forgets the inbox and its token")
    func disconnect() async {
        let host = InboxHost()
        let model = await signedIn(host)
        await model.inbox.activate()
        await model.inbox.connect(token: "ghp_inbox")
        #expect(!model.inbox.notifications.isEmpty)
        await model.disconnect()
        #expect(model.inbox.notifications.isEmpty && model.inbox.access == .unknown)
        #expect(await host.credentials.isEmpty)
    }

    private func signedIn(_ host: InboxHost, storage: any GitHubInboxStorage = InboxMemoryStorage()) async -> GitHubService {
        let model = GitHubService(request: { method, parameters in try await host.request(method, parameters) },
                                  inbox: GitHubInbox(storage: storage, pause: { _ in try Task.checkCancellation() }))
        await model.restore()
        return model
    }

    private func finished(_ inbox: GitHubInbox) async {
        for _ in 0 ..< 2000 where inbox.clearing != nil { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(inbox.clearing == nil)
    }
}

@Suite("The agent's inbox commands")
struct GitHubInboxCommandsTests {
    @Test("The list tells the noise apart and gives what marking done needs")
    func list() async throws {
        let host = InboxHost()
        await host.fill(60)
        await host.setState(60, "MERGED")
        let result = try await commands(host).execute(commandID: "com.nora.github.listNotifications", arguments: .object([:]))
        #expect(result["items"].array.count == 50)
        #expect(result["nextPage"].int == 2)
        let row = result["items"][0]
        #expect(row["id"].text == "60" && row["number"].int == 60)
        #expect(row["state"].text == "merged" && row["noise"].text == "finished")
        #expect(result["items"][1]["noise"].isNull)
    }

    @Test("Marking done says how far it came when GitHub refuses one")
    func markDone() async throws {
        let host = InboxHost(), told = ToldIDs()
        await host.fill(3)
        await host.refuse("2", status: 429)
        let ids: GitHubValue = .array(["3", "3", "2", "1"].map(GitHubValue.string))
        let result = try await commands(host, onDone: { await told.add($0) }).execute(commandID: "com.nora.github.markNotificationsDone", arguments: .object(["ids": ids]))
        #expect(result["done"] == .array([.string("3")]))
        #expect(!result["stopped"].text.isEmpty)
        #expect(await host.removed == ["3"])
        #expect(await told.ids == ["3"])
    }

    @Test("Marking done takes ids only, and not too many", arguments: [
        .null, .array([]), .array([.number(3)]), .array([.string("3/subscription")]), .array((0 ... 30).map { .string(String($0)) }),
    ] as [GitHubValue])
    func invalidIDs(ids: GitHubValue) async {
        let host = InboxHost()
        await #expect(throws: GitHubCommandError.self) {
            try await commands(host).execute(commandID: "com.nora.github.markNotificationsDone", arguments: .object(["ids": ids]))
        }
        #expect(await host.removed.isEmpty)
    }

    private func commands(_ host: InboxHost, onDone: @escaping @Sendable ([String]) async -> Void = { _ in }) -> GitHubCommands {
        let transport = GitHubHostTransport { method, parameters in try await host.request(method, parameters) }
        return GitHubCommands(api: GitHubAPI(token: "ghu_app", transport: transport),
                              inbox: GitHubCommandInbox(api: { GitHubAPI(token: "ghp_inbox", transport: transport) }, onDone: onDone, pause: { _ in }))
    }
}

actor ToldIDs {
    var ids: [String] = []
    func add(_ new: [String]) { ids += new }
}

@MainActor
final class InboxMemoryStorage: GitHubInboxStorage {
    private var values: [String: Data] = [:]
    func data(for key: String) -> Data? { values[key] }
    func set(_ data: Data?, for key: String) { values[key] = data }
}

/// GitHub's notifications as Nora's network request sees them: a GitHub App's sign-in is refused, as the
/// real ones are.
actor InboxHost {
    var credentials: [String: String]
    private(set) var removed: [String] = []
    private(set) var muted: [String] = []
    private var paths: [String] = []
    private var ids = [1, 2]
    private var states: [Int: String] = [:]
    private var refusals: [String: Int] = [:]
    private var touched: Set<Int> = []
    private var listsRemoved = false
    private var read: Set<Int> = []
    private var isHidden = false
    private var hasRepoScope = false
    private var drops = 0
    private var holdsLaterPages = false

    init(connection: String = "ghu_app") { credentials = ["connection": #"{"token":"\#(connection)"}"#] }

    func fill(_ count: Int) { ids = Array(1 ... count) }
    func setState(_ number: Int, _ state: String) { states[number] = state }
    /// Opened on github.com: listed only where all are asked for.
    func read(_ id: Int) { read.insert(id) }
    func refuse(_ id: String, status: Int?) { refusals[id] = status }
    func touch(_ id: Int) { touched.insert(id) }
    func keepListingRemoved() { listsRemoved = true }
    /// The repository is private: neither the GitHub App nor a token without the `repo` scope sees it.
    func hidePrivateRepository() { isHidden = true }
    func addRepoScope() { hasRepoScope = true }
    /// The next requests never reach GitHub.
    func drop(_ count: Int) { drops = count }
    private func sees(_ token: String) -> Bool { !isHidden || (hasRepoScope && token == "ghp_inbox") }
    func count(_ path: String) -> Int { paths.count { $0 == path } }

    /// GitHub has not answered for any page but the first.
    func holdLaterPages(_ holds: Bool) { holdsLaterPages = holds }

    func request(_ method: String, _ parameters: GitHubValue) async throws -> GitHubValue {
        while holdsLaterPages, parameters["url"].text.contains(/[?&]page=([2-9]|\d\d)/) { try await Task.sleep(for: .milliseconds(1)) }
        let key = parameters["key"].text
        switch method {
        case "credentials.get": return credentials[key].map(GitHubValue.string) ?? .null
        case "credentials.set": credentials[key] = parameters["value"].text; return .bool(true)
        case "credentials.delete": credentials[key] = nil; return .bool(true)
        case "network.request": break
        default: return .bool(true)
        }
        let url = try #require(URLComponents(string: parameters["url"].text))
        let token = parameters["headers"]["Authorization"].text.replacingOccurrences(of: "Bearer ", with: "")
        if drops > 0 { drops -= 1; throw URLError(.networkConnectionLost) }
        paths.append(url.path)
        switch url.path {
        case "/repos/org/repo": return try sees(token) ? answer(.object(["full_name": .string("org/repo")])) : answer(.object(["message": .string("Not Found")]), status: 404)
        case "/user": return try answer(.object(["login": .string(token == "ghp_other" ? "someone" : "me")]))
        case "/graphql": return try answer(.object(["data": sees(token) ? threads(asked: parameters["body"].text) : .object(["r0": .null])]))
        case "/notifications": return try list(url, token: token, since: parameters["headers"]["If-Modified-Since"].string)
        default: return try change(url.path, method: parameters["method"].text)
        }
    }

    private func list(_ url: URLComponents, token: String, since: String?) throws -> GitHubValue {
        guard token.hasPrefix("ghp_"), token != "ghp_noscope" else { return try answer(.object(["message": .string("Resource not accessible")]), status: 403) }
        let page = url.queryItems?.first { $0.name == "page" }?.value.flatMap(Int.init) ?? 1
        let all = url.queryItems?.contains { $0.name == "all" && $0.value == "true" } == true
        // GitHub lists what is done as it does what was read.
        let isUnread = { [read, touched, listsRemoved, removed] id in touched.contains(id) || !read.contains(id) && (listsRemoved || !removed.contains(String(id))) }
        let listed = ids.filter { all || isUnread($0) }.reversed().map { $0 }
        let version = "v\(listed.count)-\(listed.first ?? 0)"
        if since == version { return try answer(.null, status: 304) }
        let rows = listed.dropFirst((page - 1) * 50).prefix(50).map { id in
            GitHubValue.notification(id, path: "pulls/\(id)", updated: touched.contains(id) ? 5000 : id, isPrivate: isHidden, isUnread: isUnread(id))
        }
        let last = max(1, (listed.count + 49) / 50)
        return try answer(.array(rows), headers: ["last-modified": .string(version),
                                                  "link": .string("<https://api.github.com/notifications?per_page=50&page=\(last)>; rel=\"last\"")])
    }

    /// Answers the one repository the tests use, for the numbers the query names.
    private func threads(asked query: String) -> GitHubValue {
        let numbers = query.matches(of: #/n(\d+): issueOrPullRequest/#).compactMap { Int($0.1) }
        let rows = numbers.map { number in
            ("n\(number)", GitHubValue.object(["state": .string(states[number] ?? "OPEN"), "author": .object(["login": .string("mia"), "__typename": .string("User")])]))
        }
        return .object(["r0": .object(Dictionary(uniqueKeysWithValues: rows))])
    }

    private func change(_ path: String, method: String) throws -> GitHubValue {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 3, parts[0] == "notifications", parts[1] == "threads" else { return try answer(.array([])) }
        if method == "GET" { return try answer(.notification(Int(parts[2]) ?? 0, path: "pulls/\(parts[2])")) }
        if let status = refusals[parts[2]] { return try answer(.object(["message": .string("No")]), status: status) }
        if method == "PUT" { muted.append(parts[2]); return try answer(.object(["ignored": .bool(true)])) }
        removed.append(parts[2])
        return try answer(.null, status: 204)
    }

    private func answer(_ data: GitHubValue, status: Int = 200, headers: [String: GitHubValue] = [:]) throws -> GitHubValue {
        let text = data.isNull ? "" : String(decoding: try JSONEncoder().encode(data), as: UTF8.self)
        return .object(["status": .number(Double(status)), "headers": .object(headers), "bodyText": .string(text)])
    }
}

extension GitHubValue {
    /// A notification as GitHub lists it; a higher `updated` is newer.
    static func notification(_ id: Int, repository: String = "org/repo", type: String = "PullRequest", path: String? = "pulls/1", title: String = "Change",
                             reason: String = "subscribed", lastRead: Bool = false, comment: Bool = false, updated: Int? = nil, isPrivate: Bool = false, isUnread: Bool = true) -> GitHubValue {
        let api = "https://api.github.com/repos/\(repository)/"
        return .object([
            "id": .string(String(id)), "reason": .string(reason), "unread": .bool(isUnread),
            "updated_at": .string(Date(timeIntervalSince1970: 1_790_000_000 + Double(updated ?? id) * 60).formatted(.iso8601)),
            "last_read_at": lastRead ? .string("2026-01-01T00:00:00Z") : .null,
            "repository": .object(["full_name": .string(repository), "private": .bool(isPrivate)]),
            "subject": .object(["type": .string(type), "title": .string(title), "url": path.map { .string(api + $0) } ?? .null,
                                "latest_comment_url": comment ? .string(api + "issues/comments/1") : .null]),
        ])
    }
}
