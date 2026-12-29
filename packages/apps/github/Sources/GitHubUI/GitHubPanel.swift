import GitHubCore
import SwiftUI

public struct GitHubPanel: View {
    @Bindable private var service: GitHubService
    @State private var showsConnection = false
    @State private var showsMerge = false
    @State private var commentDrafts: [String: String] = [:]
    @State private var inbox: GitHubInboxModel
    @FocusState private var searchFocused: Bool

    public init(service: GitHubService) {
        self.service = service
        _inbox = State(initialValue: GitHubInboxModel(service: service))
    }

    public var body: some View {
        Group {
            if service.user == nil { connection }
            else {
                GitHubInboxView(model: inbox, drafts: $commentDrafts, searchFocused: $searchFocused, reconnect: { showsConnection = true })
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await service.restore() }
        .onAppear { service.onUIAction = perform }
        .onDisappear { service.onUIAction = nil }
        .onChange(of: service.user?["login"].text) { old, new in
            if old != new { commentDrafts.removeAll() }
        }
        .sheet(isPresented: $showsConnection) { GitHubConnectionView(service: service) }
        .sheet(isPresented: $showsMerge) { GitHubMergeView(service: service) }
        .environment(\.githubImages, service.images)
        .environment(\.openURL, OpenURLAction { url in
            Task { try? await service.openURL(url) }
            return .handled
        })
        .accessibilityIdentifier("github.panel")
    }

    /// What Nora's toolbar and Escape ask for; false leaves it to Nora.
    private func perform(_ action: String) -> Bool {
        switch action {
        case "focusSearch": searchFocused = true; return true
        case "merge": showsMerge = true; return true
        case "refresh": Task { await refresh() }; return true
        case "closeDetails": return closeTopmost()
        default: return false
        }
    }

    private func closeTopmost() -> Bool {
        if showsMerge {
            if !service.isMerging { service.cancelMerge(); showsMerge = false }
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
        VStack(spacing: 16) {
            GitHubIcon(kind: .open, size: 38).foregroundStyle(.secondary)
            Text(GHL("GitHub, in Nora")).font(.title2.weight(.semibold))
            Text(GHL("Your issues, reviews, and pull requests in one place."))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(GHL("Connect GitHub")) { showsConnection = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
            if let error = service.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GitHubPanelStyle.background)
    }
}
