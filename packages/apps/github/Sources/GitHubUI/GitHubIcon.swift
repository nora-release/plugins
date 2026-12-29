import GitHubCore
import Hugeicons
import SwiftUI
import ThemeKit

/// The icons of what GitHub has, the same wherever each is shown.
enum GitHubIcons {
    static let issue = Hugeicon.quiz05
    static let pullRequest = Hugeicon.gitPullRequest
    static let discussion = Hugeicon.bubbleChat
    static let commit = Hugeicon.gitCommit
    static let checks = Hugeicon.checkList
    static let files = Hugeicon.fileDiff
    static let release = Hugeicon.package
    static let security = Hugeicon.securityCheck
    static let other = Hugeicon.notification01
}

/// How an issue or a pull request stands, as GitHub marks it.
extension GitHubThreadState.Status {
    func icon(isPullRequest: Bool) -> Hugeicon {
        guard isPullRequest else { return GitHubIcons.issue }
        return switch self {
        case .open: GitHubIcons.pullRequest
        case .draft: .gitPullRequestDraft
        case .closed: .gitPullRequestClosed
        case .merged: .gitMerge
        }
    }

    var color: Color {
        switch self {
        case .open: .hueGreen
        case .draft: .textSecondary
        case .closed: .hueRed
        case .merged: .huePurple
        }
    }

    public var title: String {
        switch self {
        case .open: GHL("Open")
        case .draft: GHL("Draft")
        case .closed: GHL("Closed")
        case .merged: GHL("Merged")
        }
    }
}

/// The icons Nora's toolbar draws for the panel, as SVG.
public enum GitHubNativeIcon {
    public static func svg(for item: GitHubValue) -> String { svg(item.status.icon(isPullRequest: item.isPullRequest)) }
    public static var mergeSVG: String { svg(.gitMerge) }

    static func svg(_ icon: Hugeicon) -> String {
        let shapes = icon.layers.map { layer in
            let stroke = layer.strokeWidth > 0 ? " stroke=\"currentColor\" stroke-width=\"\(layer.strokeWidth)\"" : ""
            return "<path d=\"\(layer.data)\" fill=\"\(layer.filled ? "currentColor" : "none")\"\(stroke)/>"
        }
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><g stroke-linecap=\"round\" stroke-linejoin=\"round\">\(shapes.joined())</g></svg>"
    }
}
