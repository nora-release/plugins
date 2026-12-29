import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

/// Takes the inbox's place while the account is connected in a way that does not show its notifications.
struct GitHubInboxSignInView: View {
    /// Why, when it is not that the token may not.
    let error: String?
    let reconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Icon(.inbox, size: 32, color: .textSecondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(GHL("Connect your notifications")).font(.app(size: 17, weight: .semibold))
                Text(error ?? GHL("Your current connection cannot read them. Sign in with GitHub again, or use a classic token that has the notifications scope."))
                    .foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Button(GHL("Reconnect Account"), variant: .primary, action: reconnect)
        }
        .frame(maxWidth: 440).padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("github.inbox.signIn")
    }
}
