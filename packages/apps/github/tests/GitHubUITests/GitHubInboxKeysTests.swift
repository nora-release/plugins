import AppKit
import SwiftUI
import Testing
@testable import GitHubCore
@testable import GitHubUI

/// The inbox's keys change GitHub for good, so they must reach it only from the list.
@MainActor
struct GitHubInboxKeysTests {
    @Test func keysWorkFromTheListAndNotWhileTyping() async throws {
        let model = await GitHubInboxModelTests.model()
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: InboxPage(model: model))
        window.contentView = host
        try await settle(host)

        let search = try #require(descendants(of: host).compactMap { $0 as? NSTextField }.first { $0.isEditable })
        model.selection = nil
        window.makeFirstResponder(search)
        try await settle(host)
        try await type("j", in: window, host)
        try await type("e", in: window, host)
        #expect(model.query == "je")
        #expect(model.selection == nil && model.inbox.notifications.count == 5)

        model.query = ""
        try await settle(host)
        try await type("\r", code: 36, in: window, host)
        try await type("j", in: window, host)
        #expect(model.query.isEmpty && model.selection == "5")
        try await type("e", in: window, host)
        #expect(model.inbox.notifications.map(\.id) == ["4", "3", "2", "1"])
        model.selection = nil
        try await settle(host)
        try await type("/", in: window, host)
        try await type("n", in: window, host)
        #expect(model.query == "n" && model.inbox.notifications.count == 4)
        #expect(!window.isVisible)
    }

    private func type(_ text: String, code: UInt16 = 0, in window: NSWindow, _ host: NSView) async throws {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                                      isARepeat: false, keyCode: code))
            window.sendEvent(event)
        }
        try await settle(host)
    }

    private func settle(_ host: NSView) async throws {
        for _ in 0 ..< 10 { try await Task.sleep(for: .milliseconds(10)); host.layoutSubtreeIfNeeded() }
    }

    private func descendants(of view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }

    private struct InboxPage: View {
        let model: GitHubInboxModel
        @State private var drafts: [String: String] = [:]

        var body: some View {
            GitHubInboxView(model: model, drafts: $drafts, reconnect: {})
        }
    }
}

/// Takes keys as a window in front does, without ever being on screen.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
