import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

public struct GitHubPanel: View {
    @Bindable private var service: GitHubService
    /// The theme Nora draws with, by its id.
    private let theme: String?
    /// Whether that theme is dark, for the menus and dialogs, which are windows of their own.
    private let isDark: Bool?
    /// The theme the page was drawn with: its colours are read as it draws, so another one draws it again.
    @State private var drawnTheme = Theme.current.id
    @State private var showsConnection = false
    @State private var showsMerge = false
    @State private var commentDrafts: [String: String] = [:]
    @State private var inbox: GitHubInboxModel

    public init(service: GitHubService, theme: String? = nil, isDark: Bool? = nil) {
        self.service = service
        self.theme = theme
        self.isDark = isDark
        _inbox = State(initialValue: GitHubInboxModel(service: service))
    }

    public var body: some View {
        page
            .background(Color.themed { $0.window.panel })
            .id(drawnTheme)
            .font(.app(size: 13))
            .foregroundStyle(.textPrimary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task { await service.restore() }
            .onChange(of: theme, initial: true) { _, theme in
                guard let theme else { return }
                Theme.select(theme)
                drawnTheme = Theme.current.id
            }
            .onChange(of: isDark, initial: true) { _, isDark in
                guard let isDark else { return }
                NSApplication.shared.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            }
            .onAppear { service.onUIAction = perform }
            .onDisappear { service.onUIAction = nil }
            .onChange(of: service.user?["login"].text) { old, new in
                if old != new { commentDrafts.removeAll() }
            }
            .environment(\.githubImages, service.images)
            .environment(\.openURL, OpenURLAction { url in
                Task { try? await service.openURL(url) }
                return .handled
            })
            .accessibilityIdentifier("github.panel")
    }

    private var page: some View {
        Group {
            if service.user == nil {
                connection
            } else {
                GitHubInboxView(model: inbox, drafts: $commentDrafts, reconnect: { showsConnection = true })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GitHubConnectionDialog(service: service, isOpen: $showsConnection)
            GitHubMergeDialog(service: service, isOpen: $showsMerge)
        }
    }

    /// What Nora's toolbar and Escape ask for; false leaves it to Nora.
    private func perform(_ action: String) -> Bool {
        switch action {
        case "focusSearch": inbox.focusSearch(); return true
        case "merge": showsMerge = true; return true
        case "refresh": Task { await refresh() }; return true
        case "closeDetails": return closeTopmost()
        default: return false
        }
    }

    private func closeTopmost() -> Bool {
        if showsMerge {
            if !service.isMerging { showsMerge = false }
        } else if showsConnection {
            showsConnection = false
        } else if inbox.sheet != nil {
            inbox.sheet = nil
        } else if inbox.selection != nil {
            inbox.selection = nil
        } else {
            return false
        }
        return true
    }

    private func refresh() async {
        async let list: Void = service.inbox.refresh()
        if let item = service.selectedItem { await service.selectItem(item) }
        await list
    }

    private var connection: some View {
        VStack(spacing: 20) {
            Empty(GHL("GitHub, in Nora"), description: GHL("Your issues, reviews, and pull requests in one place."), icon: .github) {
                Button(GHL("Connect GitHub"), variant: .primary) { showsConnection = true }
            }
            if let error = service.error { GitHubFailure(message: error).frame(maxWidth: 420) }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
