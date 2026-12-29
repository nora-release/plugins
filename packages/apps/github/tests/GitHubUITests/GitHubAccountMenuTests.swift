import AppKit
import SwiftUI
import Testing
@testable import GitHubCore
@testable import GitHubUI

@MainActor
struct GitHubAccountMenuTests {
    @Test func aLoadedAvatarStaysAvatarSizedBesideTheAccountMenu() throws {
        let service = GitHubService()
        service.user = .object(["id": .number(1), "login": .string("a-long-github-account-name"),
                                "avatar_url": .string("https://avatars.githubusercontent.com/u/1")])
        let host = NSHostingView(rootView: GitHubAccountMenu(service: service, reconnect: {}))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == NSSize(width: 24, height: 24))
    }
}
