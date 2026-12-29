import GitHubCore
import SwiftUI

/// The picture of the account that owns a repository, a person or an organization, in a rounded square;
/// the repository's tinted initial stands in until it loads, or when it can't.
struct GitHubRepositoryOwnerAvatar: View {
    let repository: String
    var size: CGFloat = 22

    private var owner: String { repository.repositoryParts.owner }
    var url: URL? { GitHubImages.url(login: owner, avatarURL: nil) }

    var body: some View {
        GitHubRemoteImage(url: url) {
            Text(String(repository.repositoryParts.name.first { $0.isLetter || $0.isNumber } ?? "#").uppercased())
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.78))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GitHubPanelStyle.tint(for: repository))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.27))
        .overlay(RoundedRectangle(cornerRadius: size * 0.27).strokeBorder(GitHubPanelStyle.cardBorder))
        .help(owner)
        .accessibilityHidden(true)
    }
}

extension String {
    /// A repository's full name, such as `vuejs/core`, as its owner and its own name.
    var repositoryParts: (owner: String, name: String) {
        let parts = split(separator: "/", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : ("", self)
    }
}
