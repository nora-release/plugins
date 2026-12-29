import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

public struct GitHubPanel: View {
    @Bindable private var model: GitHubPanelModel
    /// The theme Nora draws with, by its id.
    private let theme: String?
    /// Whether that theme is dark, for the menus and dialogs, which are windows of their own.
    private let isDark: Bool?
    /// The theme the page was drawn with: its colours are read as it draws, so another one draws it again.
    @State private var drawnTheme = Theme.current.id

    private var service: GitHubService { model.service }

    public init(model: GitHubPanelModel, theme: String? = nil, isDark: Bool? = nil) {
        self.model = model
        self.theme = theme
        self.isDark = isDark
    }

    public var body: some View {
        page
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
            .onChange(of: model.sidebar, initial: true) { Task { await service.onPresentationChange?() } }
            .onChange(of: service.user?["login"].text) { old, new in
                if old != new { model.commentDrafts.removeAll() }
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
            if service.user != nil {
                GitHubInboxView(model: model.inbox, drafts: $model.commentDrafts, reconnect: { model.showsConnection = true })
            } else if service.restored {
                connection
            } else {
                restoring
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GitHubConnectionDialog(service: service, isOpen: $model.showsConnection)
            GitHubMergeDialog(service: service, isOpen: $model.showsMerge)
        }
    }

    /// The account may well be connected, so nothing here asks to connect it.
    private var restoring: some View {
        Group {
            if let error = service.restoreError {
                GitHubFailure(message: error) { Task { await service.restore() } }.frame(maxWidth: 420)
            } else {
                Spin()
            }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.themed { $0.window.background })
    }

    private var connection: some View {
        VStack(spacing: 20) {
            Empty(GHL("GitHub, in Nora"), description: GHL("Your issues, reviews, and pull requests in one place."), icon: .github) {
                Button(GHL("Connect GitHub"), variant: .primary) { model.showsConnection = true }
            }
            if let error = service.error { GitHubFailure(message: error).frame(maxWidth: 420) }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.themed { $0.window.background })
    }
}
