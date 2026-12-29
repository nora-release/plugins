import GitHubCore
import SwiftUI

/// Asks for the token the inbox reads with, which GitHub does not give to the panel's own sign-in.
struct GitHubInboxSetupView: View {
    static let tokenPage = URL(string: "https://github.com/settings/tokens/new?scopes=notifications&description=Nora%20Inbox")!

    let inbox: GitHubInbox
    let openURL: (URL) -> Void
    @State private var token = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            GitHubIcon(kind: .inbox, size: 32).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(GHL("Connect your notifications")).font(.title2.weight(.semibold))
                Text(GHL("GitHub only shows notifications to a classic token, so the inbox needs one of its own. The notifications scope is enough for the list and gives no access to code. Tick repo as well to open private repositories here."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button(GHL("Create a Token on GitHub")) { openURL(Self.tokenPage) }.controlSize(.large)
            VStack(alignment: .leading, spacing: 8) {
                Text(GHL("Then paste it here")).font(.system(size: 12, weight: .medium))
                HStack(spacing: 8) {
                    SecureField("ghp_…", text: $token)
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                        .onSubmit(connect)
                        .accessibilityLabel(GHL("GitHub token"))
                        .accessibilityIdentifier("github.inbox.token")
                    Button(action: connect) {
                        HStack(spacing: 6) {
                            if inbox.isConnecting { ProgressView().controlSize(.mini) }
                            Text(GHL("Connect"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(inbox.isConnecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error = inbox.error {
                    Text(error).font(.system(size: 12)).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 440).padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("github.inbox.setup")
    }

    private func connect() {
        Task {
            await inbox.connect(token: token)
            if inbox.access == .granted { token = "" }
        }
    }
}
