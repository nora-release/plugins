import AppKit
import GitHubCore
import SwiftUI

private struct GitHubImagesKey: EnvironmentKey {
    static let defaultValue: GitHubImages? = nil
}

extension EnvironmentValues {
    /// Where the panel's pictures come from; without it, every picture shows its placeholder.
    var githubImages: GitHubImages? {
        get { self[GitHubImagesKey.self] }
        set { self[GitHubImagesKey.self] = newValue }
    }
}

/// A picture GitHub serves, fetched through Nora; the placeholder shows until it is there, or when it
/// can't be had.
struct GitHubRemoteImage<Picture: View, Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let picture: (NSImage) -> Picture
    @ViewBuilder let placeholder: () -> Placeholder
    @Environment(\.githubImages) private var images
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { picture(image) } else { placeholder() }
        }
        .task(id: url) {
            image = nil
            guard let url, let images else { return }
            let data = await images.data(url)
            guard !Task.isCancelled else { return }
            image = data.flatMap(NSImage.init(data:))
        }
    }
}
