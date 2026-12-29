import Foundation
import Testing
@testable import GitHubCore

@Suite("The inbox's token where the sign-in is refused")
struct GitHubReachTests {
    @Test("A repository the sign-in is refused is asked of the other token, and only of it from then on", arguments: [404, 403])
    func fallsBack(status: Int) async throws {
        let transport = TwoTokenTransport(refusal: status, repositories: ["org/hidden"])
        let api = GitHubAPI(token: "main", alternative: .init(token: "inbox", reach: GitHubReach()), transport: transport)
        #expect(try await api.request(path: "/repos/org/hidden/pulls/1").status == 200)
        #expect(try await api.request(path: "/repos/Org/Hidden/pulls/1/files?per_page=100").status == 200)
        #expect(try await api.request(path: "/repos/org/open/pulls/1").status == 200)
        #expect(await transport.tokens == ["main", "inbox", "inbox", "main"])
    }

    @Test("A repository goes back to the sign-in once the other token stops reaching it")
    func fallsForward() async throws {
        let transport = TwoTokenTransport(refusal: 401, repositories: ["org/moved"], allowed: ["main"])
        let reach = GitHubReach()
        reach.insert("org/moved")
        let api = GitHubAPI(token: "main", alternative: .init(token: "inbox", reach: reach), transport: transport)
        for _ in 1 ... 2 { #expect(try await api.request(path: "/repos/org/moved/pulls/1").status == 200) }
        #expect(await transport.tokens == ["inbox", "main", "main"])
    }

    @Test("When neither may, the sign-in's own refusal is told")
    func bothRefused() async {
        let transport = TwoTokenTransport(refusal: 403, repositories: ["org/hidden"], allowed: [])
        let api = GitHubAPI(token: "main", alternative: .init(token: "inbox", reach: GitHubReach()), transport: transport)
        await #expect(throws: GitHubAPIError.forbidden) { _ = try await api.request(path: "/repos/org/hidden") }
    }

    @Test("Only repositories go to the other token, and never the same one twice")
    func onlyRepositories() async {
        let transport = TwoTokenTransport(refusal: 404, repositories: ["org/hidden"], allowed: [], refusesEverything: true)
        let api = GitHubAPI(token: "main", alternative: .init(token: "inbox", reach: GitHubReach()), transport: transport)
        await #expect(throws: GitHubAPIError.notFound) { _ = try await api.request(path: "/user/repos") }
        let same = GitHubAPI(token: "main", alternative: .init(token: "main", reach: GitHubReach()), transport: transport)
        await #expect(throws: GitHubAPIError.notFound) { _ = try await same.request(path: "/repos/org/hidden") }
        #expect(await transport.tokens == ["main", "main"])
    }

    @Test("A dropped connection is tried again when reading, never when writing")
    func droppedConnection() async throws {
        let reading = DroppingTransport(drops: 1)
        #expect(try await GitHubAPI(token: "main", transport: reading).request(path: "/user").status == 200)
        #expect(await reading.count == 2)
        let writing = DroppingTransport(drops: 1)
        await #expect(throws: GitHubAPIError.networkUnavailable) {
            _ = try await GitHubAPI(token: "main", transport: writing).request(path: "/repos/org/repo/issues/1/comments", method: "POST", body: .object([:]))
        }
        #expect(await writing.count == 1)
    }
}

private actor TwoTokenTransport: GitHubHTTPTransport {
    private(set) var tokens: [String] = []
    private let refusal: Int
    private let repositories: Set<String>
    private let allowed: Set<String>
    private let refusesEverything: Bool

    init(refusal: Int, repositories: Set<String>, allowed: Set<String> = ["inbox"], refusesEverything: Bool = false) {
        self.refusal = refusal; self.repositories = repositories; self.allowed = allowed; self.refusesEverything = refusesEverything
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let token = request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "") ?? ""
        tokens.append(token)
        let isHidden = repositories.contains { request.url!.path.lowercased().hasPrefix("/repos/" + $0) }
        let status = refusesEverything || (isHidden && !allowed.contains(token)) ? refusal : 200
        return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!)
    }
}

private actor DroppingTransport: GitHubHTTPTransport {
    private(set) var count = 0
    private var drops: Int
    init(drops: Int) { self.drops = drops }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        count += 1
        if drops > 0 { drops -= 1; throw URLError(.networkConnectionLost) }
        return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!)
    }
}
