import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

struct GitHubCommentComposer: View {
    let service: GitHubService
    @Binding var draft: String
    @State private var preview = false

    private var isEmpty: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            GitHubAvatar(person: service.user ?? .null, size: 32)
            VStack(alignment: .leading, spacing: 8) {
                if preview {
                    Block(variant: .outlined, padding: 14) { GitHubMarkdownView(source: draft) }
                } else {
                    TextArea(value: $draft, placeholder: GHL("Leave a comment…"), autoSize: .rows(min: 4, max: 16))
                        .accessibilityIdentifier("github.comment.draft")
                }
                HStack(spacing: 10) {
                    Button(preview ? GHL("Write") : GHL("Preview"), variant: .text, size: .small, icon: preview ? .pencilEdit02 : .view, disabled: isEmpty && !preview) {
                        preview.toggle()
                    }
                    Spacer(minLength: 0)
                    if let notice = service.commentNotice { Text(notice).font(.app(size: 12)).foregroundStyle(.hueGreen) }
                    Button(GHL("Comment"), variant: .primary, size: .small, disabled: isEmpty || service.detail?["locked"].bool == true,
                           loading: service.isPostingComment, action: post)
                        .accessibilityIdentifier("github.comment.submit")
                }
                if let error = service.commentError { GitHubFailure(message: error) }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 4)
    }

    private func post() {
        guard !service.isPostingComment else { return }
        let submitted = draft
        Task {
            await service.postComment(submitted)
            if service.commentNotice != nil, service.commentError == nil, draft == submitted { draft = ""; preview = false }
        }
    }
}
