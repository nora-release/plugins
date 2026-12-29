import Foundation
import Testing
@testable import GitHubCore

@Suite("The connection to GitHub")
struct GitHubConnectionTests {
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
