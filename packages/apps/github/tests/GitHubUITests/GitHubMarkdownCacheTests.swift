import Testing
@testable import GitHubCore
@testable import GitHubUI

@MainActor
struct GitHubMarkdownCacheTests {
    @Test func aBodyIsParsedOnceAndKept() {
        let cache = GitHubMarkdownCache()
        let html = #"<img src="https://camo.githubusercontent.com/a/68747470733a2f2f612e636f2f622e706e67">"#
        let first = cache.body("Hello **there**\n\n![b](https://a.co/b.png)", html: html)
        let second = cache.body("Hello **there**\n\n![b](https://a.co/b.png)", html: html)
        #expect(first.rendered == second.rendered && first.pieces == second.pieces)
        #expect(first.pieces == [.text("Hello **there**\n\n![b](<https://a.co/b.png>)")])
        #expect(first.rendered.count == 1)
        #expect(GitHubImageSources.resolve("https://a.co/b.png", in: first.rendered)?.host == "camo.githubusercontent.com")
    }
}
