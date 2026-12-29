import ExtensionFoundation
import ExtensionKit
import Foundation
import GitHubCore
import GitHubUI
import NoraPluginKit
import SwiftUI

@main @MainActor
final class GitHubPlugin: NSObject, AppExtension {
    private let credentialCoordinator: GitHubCredentialCoordinator
    private let commands: GitHubService
    /// The panel's own model, once there is one: told what the agent does to the inbox it shows.
    private let panel = GitHubPanelReference()
    override required init() {
        let coordinator = GitHubCredentialCoordinator()
        credentialCoordinator = coordinator
        commands = GitHubService(credentialCoordinator: coordinator)
        super.init()
    }

    var configuration: AppExtensionSceneConfiguration {
        let commands = commands, panel = panel
        let commandService = NoraPluginService { request, host in
            await Self.configure(commands, host: host)
            return try await Self.invokeCommand(request, model: commands, panel: panel)
        }
        return AppExtensionSceneConfiguration(self.makePanelScene(), configuration: commandService)
    }

    private func makePanelScene() -> PrimitiveAppExtensionScene {
        let runtime = GitHubPanelRuntime(credentialCoordinator: credentialCoordinator)
        panel.model = runtime.model
        let service = NoraPluginService(handler: { request, _ in
            guard request.method == NoraPluginPanelPresentation.actionMethod else { return NoraPluginResponse(error: "Unsupported GitHub panel request.") }
            let action = try request.parameters(as: NoraPluginPanelActionInvocation.self)
            guard action.panelID == GitHubPanelRuntime.panelID else { throw NoraPluginConnectionError.unavailable }
            let handled = await runtime.model.performPanelAction(action.actionID)
            return try NoraPluginResponse(result: handled)
        }, onConnect: { host, context in
            guard context.panelID == GitHubPanelRuntime.panelID else { return }
            Task { @MainActor in await runtime.connect(host) }
        })
        return PrimitiveAppExtensionScene(id: GitHubPanelRuntime.panelID,
            content: { GitHubThemedPanel(model: runtime.panel) }, onConnection: { service.accept(connection: $0) })
    }

    fileprivate static func configure(_ model: GitHubService, host: NoraPluginHostClient) {
        model.configure { method, parameters in
            try await host.request(method: method, parameters: parameters, as: GitHubValue.self)
        }
    }

    private static func invokeCommand(_ request: NoraPluginRequest, model: GitHubService, panel: GitHubPanelReference) async throws -> NoraPluginResponse {
        guard request.method == "commands.execute" else { return NoraPluginResponse(error: "Unsupported GitHub plugin request.") }
        let input = try request.parameters(as: CommandInput.self)
        let inbox = GitHubCommandInbox(api: { try await model.inboxAPIForCommands() }, onDone: { ids in await panel.model?.inbox.forget(ids) })
        let commands = GitHubCommands(api: try await model.apiForCommands(), inbox: inbox)
        return try NoraPluginResponse(result: await commands.execute(commandID: input.commandID, arguments: input.arguments))
    }
}

/// The panel in the theme Nora is in.
private struct GitHubThemedPanel: View {
    let model: GitHubPanelModel
    private let store = NoraThemeStore.shared

    var body: some View {
        GitHubPanel(model: model, theme: store.theme?.id, isDark: store.theme?.isDark)
    }
}

@MainActor
private final class GitHubPanelReference {
    weak var model: GitHubService?
}

@MainActor
private final class GitHubPanelRuntime {
    nonisolated static let panelID = "com.nora.github.panel"
    let panel: GitHubPanelModel
    var model: GitHubService { panel.service }
    private var host: NoraPluginHostClient?
    private var isPresenting = false
    private var presentsAgain = false

    init(credentialCoordinator: GitHubCredentialCoordinator) {
        panel = GitHubPanelModel(service: GitHubService(credentialCoordinator: credentialCoordinator))
    }

    func connect(_ host: NoraPluginHostClient) async {
        self.host = host
        GitHubPlugin.configure(model, host: host)
        model.onPresentationChange = { [weak self] in await self?.present() }
        await model.activate()
    }

    private func tone(of status: GitHubThreadState.Status) -> NoraPluginPanelTone {
        switch status {
        case .merged: .purple
        case .closed: .danger
        case .draft: .muted
        case .open: .success
        }
    }

    /// One at a time, so a drag of the sidebar's edge sends only where it is by then.
    private func present() async {
        presentsAgain = true
        guard !isPresenting else { return }
        isPresenting = true
        defer { isPresenting = false }
        while presentsAgain {
            presentsAgain = false
            await send()
        }
    }

    private func send() async {
        guard let host else { return }
        let item = model.detail
        let status = item.map { item in
            NoraPluginPanelStatus(title: item.status.title, systemImage: "circle", tone: tone(of: item.status), iconSVG: GitHubNativeIcon.svg(for: item))
        }
        var actions: [NoraPluginPanelAction] = []
        if item != nil {
            actions.append(NoraPluginPanelAction(id: "handoff", title: GitHubLocalization.text("Give to Nora"), systemImage: "sparkles", isPrimary: true))
            if model.kind == .pullRequests, item?["state"].text == "open", item?["draft"].bool != true,
               model.sections[.repository]?.data["permissions"]["push"].bool == true {
                actions.append(NoraPluginPanelAction(id: "merge", title: GitHubLocalization.text("Merge"), systemImage: "arrow.triangle.merge", isEnabled: !model.isMerging, iconSVG: GitHubNativeIcon.mergeSVG))
            }
        }
        actions.append(NoraPluginPanelAction(id: "refresh", title: GitHubLocalization.text("Refresh"), systemImage: "arrow.clockwise", isEnabled: !model.isLoadingDetail))
        let sidebar = panel.sidebar
        do {
            try await host.present(NoraPluginPanelPresentation(panelID: Self.panelID, title: item?["title"].string,
                number: item?["number"].int, status: status, hasSidebar: sidebar.isAvailable, sidebarVisible: sidebar.isVisible,
                sidebarWidth: Double(sidebar.width), actions: actions))
        } catch {}
    }
}

private struct CommandInput: Decodable {
    let commandID: String
    let arguments: GitHubValue
}
