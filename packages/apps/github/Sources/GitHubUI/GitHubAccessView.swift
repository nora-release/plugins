import GitHubCore
import SwiftUI

/// Says why private repositories stay empty and gives both ways to open them to Nora. Once one is taken
/// it looks again on its own, so coming back from the browser is enough.
struct GitHubAccessView: View {
    static let tokensPage = URL(string: "https://github.com/settings/tokens")!
    private static let interval = Duration.seconds(6)
    private static let attempts = 60

    private enum Progress { case idle, checking, waiting, refused }

    let service: GitHubService
    let title: String
    let explanation: String
    /// The accounts and organizations that own the repositories.
    let owners: [String]
    /// Looks again and says whether everything can be seen now.
    let check: () async -> Bool
    @State private var progress = Progress.idle

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            way(GHL("Add the repo scope to your token"),
                GHL("Once for every repository. Open the inbox's token on GitHub, tick repo and save; the token stays the same. It then reaches your code too."),
                button: GHL("Open My Tokens")) { try? await service.openURL(Self.tokensPage) }
            if service.signsInWithApp {
                way(GHL("Or choose repositories for Nora's GitHub app"),
                    GHL("Once for each account or organization: \(owners.joined(separator: ", "))."),
                    button: GHL("Choose Repositories")) { await service.manageAccess() }
            }
            status
        }
        .frame(maxWidth: 460, alignment: .leading)
        .task(id: progress == .waiting) { await wait() }
        .accessibilityIdentifier("github.access")
    }

    private func way(_ title: String, _ text: String, button: String, action: @escaping () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium))
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(button) {
                progress = .waiting
                Task { await action() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(GitHubPanelStyle.labelFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
    }

    private var status: some View {
        HStack(spacing: 8) {
            if progress == .waiting || progress == .checking {
                ProgressView().controlSize(.small)
                Text(progress == .waiting ? GHL("Waiting for access…") : GHL("Checking…"))
            } else {
                Button(GHL("Check Again")) { Task { await checkNow() } }
                if progress == .refused { Text(GHL("Still no access.")) }
            }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 24)
    }

    private func checkNow() async {
        progress = .checking
        progress = await check() ? .idle : .refused
    }

    private func wait() async {
        guard progress == .waiting else { return }
        for _ in 0 ..< Self.attempts {
            do { try await Task.sleep(for: Self.interval) } catch { return }
            if await check() { progress = .idle; return }
        }
        progress = .idle
    }
}

/// The private repositories the inbox has notifications from and Nora cannot see.
struct GitHubInboxAccessSheet: View {
    let service: GitHubService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let hidden = service.inbox.hiddenRepositories
        VStack(alignment: .trailing, spacing: 18) {
            GitHubAccessView(service: service, title: GHL("Let Nora see your private repositories"),
                             explanation: GHL("Private repositories Nora cannot see: \(hidden.count). Their issues and pull requests stay empty, and finished ones are not folded away."),
                             owners: Set(hidden.map(\.repositoryParts.owner)).sorted()) {
                await service.inbox.readMissingStates()
                return service.inbox.hiddenRepositories.isEmpty
            }
            Button(GHL("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24).frame(width: 508)
        .onChange(of: hidden.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }
}
