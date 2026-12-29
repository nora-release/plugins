import GitHubCore
import SwiftUI

/// The signed-in account and its actions. The avatar sits beside the menu, never in its label:
/// a menu's label image becomes the native menu's image at the picture's own size.
struct GitHubAccountMenu: View {
    let service: GitHubService
    let reconnect: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            GitHubAvatar(person: service.user ?? .null, size: 24)
                .frame(width: 24, height: 24).clipShape(Circle())
                .accessibilityHidden(true)
            Menu {
                Button(GHL("Manage repository access")) { Task { await service.manageAccess() } }
                Button(GHL("Reconnect Account"), action: reconnect)
                Divider()
                Button(GHL("Disconnect"), role: .destructive) { Task { await service.disconnect() } }
            } label: {
                Text(verbatim: "").frame(minHeight: 28, maxHeight: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
            .frame(height: 28)
            .help(service.user?.login ?? "")
            .accessibilityLabel(GHL("Account"))
            .accessibilityIdentifier("github.account")
        }
        .frame(height: 30)
    }
}
