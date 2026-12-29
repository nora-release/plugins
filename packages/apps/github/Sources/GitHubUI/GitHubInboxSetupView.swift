import GitHubCore
import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

/// Asks for the token the inbox reads with, which GitHub does not give to the panel's own sign-in.
struct GitHubInboxSetupView: View {
    static let tokenPage = URL(string: "https://github.com/settings/tokens/new?scopes=notifications&description=Nora%20Inbox")!

    let inbox: GitHubInbox
    let openURL: (URL) -> Void
    @State private var token = ""

    private var hasToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Icon(.inbox, size: 32, color: .textSecondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(GHL("Connect your notifications")).font(.app(size: 17, weight: .semibold))
                Text(GHL("GitHub only shows notifications to a classic token, so the inbox needs one of its own. The notifications scope is enough for the list and gives no access to code. Tick repo as well to open private repositories here."))
                    .foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Button(GHL("Create a Token on GitHub"), icon: .linkSquare02) { openURL(Self.tokenPage) }
            VStack(alignment: .leading, spacing: 8) {
                Text(GHL("Then paste it here")).font(.app(size: 12, weight: .medium))
                HStack(spacing: 8) {
                    InputPassword(value: $token, placeholder: "ghp_…", onPressEnter: connect)
                        .accessibilityLabel(GHL("GitHub token"))
                        .accessibilityIdentifier("github.inbox.token")
                    Button(GHL("Connect"), variant: .primary, disabled: !hasToken, loading: inbox.isConnecting, action: connect)
                }
                if let error = inbox.error { GitHubFailure(message: error) }
            }
        }
        .frame(maxWidth: 440).padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("github.inbox.setup")
    }

    private func connect() {
        guard hasToken, !inbox.isConnecting else { return }
        Task {
            await inbox.connect(token: token)
            if inbox.access == .granted { token = "" }
        }
    }
}
