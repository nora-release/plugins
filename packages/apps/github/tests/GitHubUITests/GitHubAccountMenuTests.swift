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
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 30)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.height <= 30.5)
        let controls = descendants(of: host).compactMap { $0 as? NSControl }
        #expect(!controls.isEmpty)
        #expect(controls.allSatisfy { $0.frame.height <= 30 })
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
