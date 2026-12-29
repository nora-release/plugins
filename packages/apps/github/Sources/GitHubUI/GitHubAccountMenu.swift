import GitHubCore
import NoraUI
import SwiftUI

/// The signed-in account and its actions, under its picture.
struct GitHubAccountMenu: View {
    let service: GitHubService
    let reconnect: () -> Void

    var body: some View {
        DropdownMenu(items: items, placement: .bottomRight) {
            SwiftUI.Button {} label: { GitHubAvatar(person: service.user ?? .null, size: 24).contentShape(Circle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(GHL("Account"))
                .accessibilityValue(service.user?.login ?? "")
                .accessibilityIdentifier("github.account")
        }
        .frame(width: 24, height: 24)
    }

    private var items: [DropdownMenuItem] {
        let service = service, reconnect = reconnect
        return [
            DropdownMenuItem(key: "access", label: GHL("Manage repository access"), icon: .folderSecurity) { Task { await service.manageAccess() } },
            DropdownMenuItem(key: "reconnect", label: GHL("Reconnect Account"), icon: .refresh01) { reconnect() },
            .divider(),
            DropdownMenuItem(key: "disconnect", label: GHL("Disconnect"), icon: .logout01, danger: true) { Task { await service.disconnect() } },
        ]
    }
}
