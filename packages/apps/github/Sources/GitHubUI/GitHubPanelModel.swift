import CoreGraphics
import GitHubCore
import Observation

/// The panel's sidebar as Nora's window needs it, to line its title bar up with it.
public struct GitHubPanelSidebar: Equatable, Sendable {
    /// Whether the page has one: none before signing in, nor where the list and the details take turns.
    public var isAvailable = false
    public var isVisible = true
    public var width: CGFloat = 268
}

/// What the panel is at. It outlives the panel's view, so coming back from another page finds what was
/// open, searched for and typed.
@MainActor @Observable
public final class GitHubPanelModel {
    public let service: GitHubService
    let inbox: GitHubInboxModel
    var showsConnection = false
    var showsMerge = false
    var commentDrafts: [String: String] = [:]

    public init(service: GitHubService) {
        self.service = service
        inbox = GitHubInboxModel(service: service)
        service.onUIAction = { [weak self] in self?.perform($0) ?? false }
    }

    public var sidebar: GitHubPanelSidebar {
        var sidebar = inbox.sidebar
        sidebar.isAvailable = sidebar.isAvailable && service.user != nil
        return sidebar
    }

    /// What Nora's title bar and Escape ask for; false leaves it to Nora.
    private func perform(_ action: String) -> Bool {
        switch action {
        case "toggleSidebar":
            guard sidebar.isAvailable else { return false }
            inbox.sidebar.isVisible.toggle()
        case "focusSearch": inbox.focusSearch()
        case "merge": showsMerge = true
        case "refresh": Task { await refresh() }
        case "closeDetails": return closeTopmost()
        default: return false
        }
        return true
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
}
