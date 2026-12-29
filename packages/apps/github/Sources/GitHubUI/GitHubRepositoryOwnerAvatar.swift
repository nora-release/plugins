import GitHubCore
import NoraUI
import SwiftUI

/// The picture of the account that owns a repository, a person or an organization, in a rounded square;
/// the repository's initials stand in until it loads, or when it can't.
struct GitHubRepositoryOwnerAvatar: View {
    let repository: String
    var size: CGFloat = 22

    private var owner: String { repository.repositoryParts.owner }
    var url: URL? { GitHubImages.url(login: owner, avatarURL: nil) }

    var body: some View {
        GitHubRemoteImage(url: url) { picture in
            Avatar(title: owner, size: size) { Image(nsImage: picture).resizable().scaledToFill() }
        } placeholder: {
            Avatar(title: repository.repositoryParts.name, size: size, fallbackVariant: .initials)
        }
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
