import CryptoKit
import GitHubCore
import NoraUI
import SwiftUI
import UniformTypeIdentifiers

/// A body from GitHub: an issue, a comment, a check's report.
struct GitHubMarkdownView: View {
    let source: String
    private let content: GitHubMarkdownCache.Body
    @Environment(\.githubImages) private var images

    /// `html` is the body as GitHub rendered it, whose pictures GitHub serves itself.
    init(source: String, html: String = "") {
        self.source = source
        content = GitHubMarkdownCache.shared.body(source, html: html)
    }

    var body: some View {
        GitHubMarkdownPieces(pieces: content.pieces, picture: picture)
            .id(source)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func picture(_ source: String) async throws -> URL {
        guard let images, let url = GitHubImageSources.resolve(source, in: content.rendered), let data = await images.data(url) else {
            throw CocoaError(.fileReadUnknown)
        }
        return try GitHubPictureFiles.file(data, for: url)
    }
}

private struct GitHubMarkdownPieces: View {
    let pieces: [GitHubMarkdownPiece]
    let picture: @MainActor (String) async throws -> URL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case let .text(markdown):
                    Markdown(markdown, variant: .chat, enableGithubAlert: true, mediaURL: picture)
                case let .disclosure(title, pieces, isExpanded):
                    Accordion(
                        items: [AccordionItemType(key: "details") {
                            AnyView(GitHubMarkdownPieces(pieces: pieces, picture: picture))
                        } title: {
                            Text(GitHubMarkdownDocument.title(title))
                        }],
                        defaultValue: isExpanded ? ["details"] : [], variant: .outlined
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Pictures as files, which is how Nora.ui takes them; those of an earlier run are removed.
@MainActor
private enum GitHubPictureFiles {
    private static let folder: URL = {
        let folder = FileManager.default.temporaryDirectory.appending(path: "github-pictures", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        return folder
    }()

    static func file(_ data: Data, for url: URL) throws -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: name).appendingPathExtension(fileExtension(of: data))
        if FileManager.default.fileExists(atPath: file.path) { return file }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        return file
    }

    private static func fileExtension(of data: Data) -> String {
        let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
        return type?.preferredFilenameExtension ?? "svg"
    }
}

/// Parsed bodies, kept: a view is made again each time its parent redraws, and parsing a long discussion on
/// every redraw, while its sections arrive one by one, stalls the panel.
@MainActor
final class GitHubMarkdownCache {
    static let shared = GitHubMarkdownCache()
    private static let limit = 300

    struct Body {
        let pieces: [GitHubMarkdownPiece]
        let rendered: [GitHubImageSources.Rendered]
    }

    private struct Key: Hashable {
        let source: String
        let html: String
    }

    private var bodies: [Key: Body] = [:]
    private var order: [Key] = []

    func body(_ source: String, html: String) -> Body {
        let key = Key(source: source, html: html)
        if let body = bodies[key] { return body }
        let rendered = GitHubImageSources.rendered(html)
        let writer = GitHubMarkdownWriter { GitHubImageSources.resolve($0, in: rendered) != nil }
        let body = Body(pieces: writer.pieces(GitHubMarkdownDocument.parse(source)), rendered: rendered)
        bodies[key] = body
        order.append(key)
        if order.count > Self.limit { bodies[order.removeFirst()] = nil }
        return body
    }
}
