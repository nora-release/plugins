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
        #expect(inbox.sidebar.isVisible && inbox.searchRequests == 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(inbox.searchRequests == 1)

        inbox.sidebar.isAvailable = false
        inbox.selection = "1"
        inbox.focusSearch()
        #expect(inbox.selection == nil)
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
