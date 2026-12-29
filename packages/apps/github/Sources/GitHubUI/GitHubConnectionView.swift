import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

/// Signs in to GitHub, in the browser or with a token of the person's own.
struct GitHubConnectionDialog: View {
    let service: GitHubService
    @Binding var isOpen: Bool

    var body: some View {
        Modal(
            open: isOpen, title: GHL("Connect GitHub"), width: 440, cancelText: GHL("Done"), maskClosable: false,
            onCancel: { isOpen = false },
            content: { GitHubConnectionView(service: service, dismiss: { isOpen = false }) },
            footer: { buttons in
                Button(GHL("Manage repository access"), variant: .link) { Task { await service.manageAccess() } }
                Spacer(minLength: 0)
                buttons.cancel
            }
        )
        .onChange(of: service.user) { _, user in if user != nil { isOpen = false } }
    }
}

struct GitHubConnectionView: View {
    let service: GitHubService
    let dismiss: () -> Void
    @State private var token = ""

    private var hasToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(GHL("Sign in to see the issues and pull requests that need your attention.")).foregroundStyle(.textSecondary)
            if let authorization = service.deviceAuthorization {
                Block(variant: .filled, gap: 12, padding: 16) {
                    Text(GHL("Enter this code on GitHub:"))
                    HStack {
                        Text(authorization.userCode).font(.app(size: 24, weight: .medium, design: .monospaced)).textSelection(.enabled)
                        Spacer(minLength: 8)
                        CopyButton(content: authorization.userCode, title: GHL("Copy code"), size: .small)
                    }
                    Button(GHL("Open GitHub"), icon: .linkSquare02) { Task { try? await service.openURL(authorization.verificationURL) } }
                }
            } else {
                Button(GHL("Continue with GitHub"), variant: .primary, size: .large, icon: .github, loading: service.isConnecting, block: true) {
                    Task { await service.connect() }
                }
            }
            Accordion(items: [AccordionItemType(key: "token", title: GHL("Use a personal access token")) {
                HStack(spacing: 8) {
                    InputPassword(value: $token, placeholder: GHL("GitHub token"), onPressEnter: connect)
                    Button(GHL("Connect"), disabled: !hasToken, action: connect)
                }
                .padding(.vertical, 6)
            }], hoverInset: 0)
            if let error = service.error { GitHubFailure(message: error) }
        }
        .font(.app(size: 13))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func connect() {
        guard hasToken else { return }
        Task {
            await service.connectToken(token)
            if service.user != nil { token = ""; dismiss() }
        }
    }
}
