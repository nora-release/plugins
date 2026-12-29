import GitHubCore
import Hugeicons
import NoraUI
import SwiftUI
import ThemeKit

struct GitHubDiscussionCard: View {
    let value: GitHubValue
    let bodyText: String
    var isDescription = false
    var kind = GitHubConversationEntry.Kind.comment

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            GitHubAvatar(person: value.person, size: 32)
            Block(variant: .outlined) {
                HStack(spacing: 8) {
                    Text(value.person.login).font(.app(size: 13, weight: .semibold)).lineLimit(1)
                    if isDescription, let association { Tag(association, size: .small) }
                    Spacer(minLength: 8)
                    if let status = reviewStatus { Tag(status.title, color: status.color, size: .small, icon: status.icon) }
                    GitHubDate(date: value.eventDate, relative: true)
                }
                .padding(.horizontal, 14).frame(height: 38)
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    if kind == .codeComment {
                        Text(codeLocation).font(.app(size: 11, design: .monospaced)).foregroundStyle(.textSecondary)
                            .textSelection(.enabled)
                        if !value["diff_hunk"].text.isEmpty {
                            GitHubReviewContext(patch: value["diff_hunk"].text, fileName: value["path"].text)
                        }
                    }
                    if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(isDescription ? GHL("No description provided.") : kind == .review ? GHL("Submitted a review without a comment.") : GHL("No comment provided."))
                            .font(.app(size: 13)).foregroundStyle(.textSecondary)
                    } else {
                        GitHubMarkdownView(source: bodyText, html: value["body_html"].text)
                    }
                    reactions
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("github.discussion.\(isDescription ? "description" : value.id)")
    }
    private var codeLocation: String {
        let line = value["line"].int ?? value["original_line"].int
        return value["path"].text + (line.map { " · \($0)" } ?? "")
    }
    private var association: String? {
        switch value["author_association"].text {
        case "OWNER": GHL("Owner")
        case "MEMBER": GHL("Member")
        case "COLLABORATOR": GHL("Collaborator")
        default: nil
        }
    }
    private var reviewStatus: (title: String, icon: Hugeicon, color: TagColor?)? {
        guard kind == .review else { return nil }
        return switch value["state"].text.uppercased() {
        case "APPROVED": (GHL("Approved"), .checkmarkCircle02, .success)
        case "CHANGES_REQUESTED": (GHL("Changes requested"), .alertCircle, .warning)
        case "DISMISSED": (GHL("Dismissed"), .minusSignCircle, nil)
        case "PENDING": (GHL("Pending review"), .clock01, nil)
        default: (GHL("Reviewed"), GitHubIcons.discussion, nil)
        }
    }
    @ViewBuilder private var reactions: some View {
        let keys = [("+1", "👍"), ("-1", "👎"), ("laugh", "😄"), ("hooray", "🎉"), ("confused", "😕"), ("heart", "❤️"), ("rocket", "🚀"), ("eyes", "👀")]
        let visible = keys.filter { (value["reactions"][$0.0].int ?? 0) > 0 }
        if !visible.isEmpty {
            HStack(spacing: 6) {
                ForEach(visible, id: \.0) { key, emoji in Tag("\(emoji) \(value["reactions"][key].int ?? 0)", shape: .round) }
            }
        }
    }
}

struct GitHubEventRow: View {
    let entry: GitHubConversationEntry
    var body: some View {
        HStack(spacing: 9) {
            GitHubAvatar(person: entry.value.person, size: 18)
            Text(entry.title).font(.app(size: 12)).foregroundStyle(.textSecondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).tooltip(entry.title)
            if !entry.value.shortSHA.isEmpty {
                Text(entry.value.shortSHA).font(.app(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.textSecondary).textSelection(.enabled)
            }
            GitHubDate(date: entry.date, relative: true)
        }
        .frame(minHeight: 28).padding(.horizontal, 3)
    }
}

/// The lines a review comment is about.
private struct GitHubReviewContext: View {
    let patch: String
    let fileName: String
    var body: some View {
        GitHubDiff(patch: patch, fileName: fileName, layout: .unified)
            .frame(height: min(176, CGFloat(patch.split(separator: "\n").count) * 22 + 8))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.themed { $0.content.divider }) }
    }
}
