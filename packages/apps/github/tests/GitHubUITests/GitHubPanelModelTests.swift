import GitHubCore
import Testing
@testable import GitHubUI

@MainActor
struct GitHubPanelModelTests {
    @Test func theSidebarIsOffTheWindowUntilTheListIsBesideTheDetails() async {
        let panel = GitHubPanelModel(service: await GitHubInboxModelTests.model().service)
        #expect(!panel.sidebar.isAvailable)
        #expect(await panel.service.performPanelAction("toggleSidebar") == false)
        panel.inbox.sidebar.isAvailable = true
        #expect(panel.sidebar.isAvailable && panel.sidebar.isVisible)
        #expect(await panel.service.performPanelAction("toggleSidebar"))
        #expect(!panel.sidebar.isVisible)
    }

    @Test func searchingBringsTheListBack() async throws {
        let panel = GitHubPanelModel(service: await GitHubInboxModelTests.model().service), inbox = panel.inbox
        inbox.sidebar.isAvailable = true
        inbox.sidebar.isVisible = false
        #expect(await panel.service.performPanelAction("focusSearch"))
        #expect(inbox.sidebar.isVisible)
        try await waitForSearch(1, in: inbox)

        inbox.sidebar.isVisible = false
        inbox.focusSearch()
        #expect(inbox.sidebar.isVisible && inbox.searchRequests == 1, "The keyboard waits for the list to open")
        try await waitForSearch(2, in: inbox)

        inbox.sidebar.isAvailable = false
        inbox.selection = "1"
        inbox.focusSearch()
        #expect(inbox.selection == nil)
    }

    /// However long a busy machine takes to get there.
    private func waitForSearch(_ count: Int, in inbox: GitHubInboxModel) async throws {
        for _ in 0 ..< 1000 where inbox.searchRequests < count { try await Task.sleep(for: .milliseconds(10)) }
        #expect(inbox.searchRequests == count)
    }

    @Test func aFoldedRepositoryOpensForItsSelection() async throws {
        let inbox = await GitHubInboxModelTests.model()
        let group = try #require(inbox.groups.first)
        inbox.toggle(group)
        #expect(inbox.isFolded(group))
        inbox.query = "a"
        #expect(!inbox.isFolded(group))
        inbox.query = ""
        inbox.move(1)
        #expect(group.notifications.contains { $0.id == inbox.selection } && !inbox.isFolded(group))
    }
}
