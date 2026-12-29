import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

extension GitHubValue {
    var title: String { self["title"].text }
    var login: String { self["login"].string ?? self["name"].text }
    var repositoryName: String {
        if let value = self["repository"]["full_name"].string { return value }
        if let value = self["base"]["repo"]["full_name"].string { return value }
        guard let url = URL(string: self["repository_url"].text) else { return "" }
        return url.path.split(separator: "/").suffix(2).joined(separator: "/")
    }
    var itemKey: String { "\(repositoryName)#\(self["number"].int ?? 0)" }
    var isPullRequest: Bool { self["pull_request"] != .null || self["head"] != .null || self["draft"] != .null }
    var person: Self {
        if self["user"] != .null { return self["user"] }
        if self["actor"] != .null { return self["actor"] }
        return self["author"]
    }
    var eventDate: Date? {
        self["submitted_at"].date ?? self["created_at"].date ?? self["commit"]["committer"]["date"].date
            ?? self["committer"]["date"].date ?? self["commit"]["author"]["date"].date ?? self["author"]["date"].date
    }
    var shortSHA: String {
        let sha = self["sha"].string ?? self["commit_id"].string ?? self["after_commit"]["sha"].text
        return String(sha.prefix(8))
    }
    var commitTitle: String {
        let message = self["message"].string ?? self["commit"]["message"].text
        return String(message.split(separator: "\n", maxSplits: 1).first ?? "")
    }
    /// How the issue or pull request stands.
    public var status: GitHubThreadState.Status {
        if self["merged"].bool == true || self["merged_at"].string != nil || self["pull_request"]["merged_at"].string != nil { return .merged }
        if self["state"].text == "closed" { return .closed }
        return self["draft"].bool == true ? .draft : .open
    }
}

/// Dates in the language the plugin's text is shown in, so a date never switches language mid-sentence.
enum GitHubDateText {
    static let locale = Locale(identifier: Bundle.module.preferredLocalizations.first ?? "en")

    /// "2 days ago", for conversations.
    static func relative(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .wide).locale(locale))
    }

    /// "2d", for dense lists.
    static func short(_ date: Date) -> String {
        date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow).locale(locale))
    }

    static func full(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(locale))
    }
}

/// The item's state the way GitHub shows it: a filled pill with its icon.
struct GitHubStatePill: View {
    let item: GitHubValue
    var body: some View {
        let status = item.status
        Tag(status.title, color: status == .draft ? .gray : .custom(status.color), variant: .solid, shape: .round,
            icon: status.icon(isPullRequest: item.isPullRequest))
            .accessibilityElement(children: .combine)
    }
}

struct GitHubAvatar: View {
    let person: GitHubValue
    var size: CGFloat = 24
    private var url: URL? { GitHubImages.url(login: person.login, avatarURL: person["avatar_url"].string) }
    var body: some View {
        GitHubRemoteImage(url: url) { picture in
            Avatar(title: person.login, size: size, shape: .circle) { Image(nsImage: picture).resizable().scaledToFill() }
        } placeholder: {
            Avatar(title: person.login, size: size, shape: .circle, fallbackVariant: .initials)
        }
        .tooltip(person.login)
    }
}

struct GitHubDate: View {
    let date: Date?
    var relative = false
    var body: some View {
        if let date {
            Text(relative ? GitHubDateText.relative(date) : date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(GitHubDateText.locale)))
                .font(.app(size: 11)).foregroundStyle(.textSecondary).lineLimit(1)
                .tooltip(GitHubDateText.full(date))
        }
    }
}

struct GitHubChangeCount: View {
    let item: GitHubValue
    var body: some View {
        HStack(spacing: 8) {
            if let additions = item["additions"].int { Text(verbatim: "+\(additions)").foregroundStyle(Color.themed { $0.git.added }) }
            if let deletions = item["deletions"].int { Text(verbatim: "−\(deletions)").foregroundStyle(Color.themed { $0.git.deleted }) }
        }.font(.app(size: 11, weight: .medium)).monospacedDigit().fixedSize()
    }
}

/// Rows still to come: comments, or with `sidebar` a list's.
/// Placeholders for rows of one line, an icon or a picture and a name, as high as the rows they stand in for.
struct GitHubSkeletonRows: View {
    var rows = 3
    var icon: CGFloat = 16
    let height: CGFloat
    var spacing: CGFloat = 8
    private static let names: [CGFloat] = [0.34, 0.22, 0.42, 0.28, 0.37]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0 ..< rows, id: \.self) { index in
                HStack(spacing: spacing) {
                    SkeletonAvatar(size: icon, shape: .circle)
                    Skeleton(width: .fraction(Self.names[index % Self.names.count]), height: 10, radius: 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: height)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(GHL("Loading GitHub content"))
    }
}

struct GitHubSkeleton: View {
    var rows = 6
    var sidebar = false
    var inset: CGFloat?
    var body: some View {
        VStack(alignment: .leading, spacing: sidebar ? 18 : 24) {
            ForEach(0 ..< rows, id: \.self) { index in
                HStack(alignment: .top, spacing: 10) {
                    SkeletonAvatar(size: sidebar ? 24 : 30, shape: .circle)
                    SkeletonText(rows: sidebar ? 2 : 3, fontSize: sidebar ? 10 : 12, width: .fraction(1), .fraction(index.isMultiple(of: 2) ? 0.6 : 0.8), .fraction(0.4))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(inset ?? (sidebar ? 12 : 24))
        .accessibilityElement(children: .ignore).accessibilityLabel(GHL("Loading GitHub content"))
    }
}
