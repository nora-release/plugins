import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

/// Merges the open pull request: the person picks how, sees what it would do, then confirms.
struct GitHubMergeDialog: View {
    let service: GitHubService
    @Binding var isOpen: Bool
    @State private var method = GitHubMergeMethod.merge

    private var allowed: [GitHubMergeMethod] {
        GitHubMergeMethod.allCases.filter { service.sections[.repository]?.data[$0.repositorySetting].bool == true }
    }

    var body: some View {
        Modal(
            open: isOpen, title: GHL("Merge pull request"), width: 460,
            okText: service.mergeProposal == nil ? GHL("Continue") : GHL("Confirm merge"), cancelText: GHL("Cancel"),
            okDisabled: allowed.isEmpty, confirmLoading: service.isMerging, closable: !service.isMerging,
            maskClosable: false, keyboard: !service.isMerging, onOk: proceed, onCancel: { if !service.isMerging { isOpen = false } }
        ) {
            GitHubMergeView(service: service, allowed: allowed, method: $method)
        }
        .onChange(of: isOpen) { _, isOpen in
            if !isOpen { service.cancelMerge() } else if let first = allowed.first { method = first }
        }
    }

    private func proceed() {
        Task {
            guard service.mergeProposal != nil else { return await service.prepareMerge(method) }
            await service.confirmMerge()
            if service.detail?["merged"].bool == true { isOpen = false }
        }
    }
}

struct GitHubMergeView: View {
    let service: GitHubService
    let allowed: [GitHubMergeMethod]
    @Binding var method: GitHubMergeMethod

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let item = service.detail {
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: item.title + " #\(item["number"].int ?? 0)").font(.app(size: 14, weight: .semibold))
                    Text(verbatim: item["head"]["ref"].text + " → " + item["base"]["ref"].text)
                        .font(.app(size: 11, design: .monospaced)).foregroundStyle(.textSecondary)
                }
            }
            if let proposal = service.mergeProposal {
                NoraUI.Alert(
                    title: proposal.method.title,
                    description: GHL("This will merge commit \(String(proposal.headSHA.prefix(8))) into \(proposal.baseRef).") + "\n" + proposal.repository,
                    icon: .gitMerge
                )
            } else if allowed.isEmpty {
                Text(GHL("No merge methods are available for this repository.")).foregroundStyle(.textSecondary)
            } else {
                RadioGroup(
                    options: allowed.map { RadioGroupOption(value: $0.rawValue, label: $0.title, description: explanation($0)) },
                    value: Binding(get: { method.rawValue }, set: { method = $0.flatMap(GitHubMergeMethod.init) ?? method }),
                    horizontal: false, label: GHL("Merge pull request")
                )
            }
            if let error = service.mergeError { GitHubFailure(message: error) }
        }
        .font(.app(size: 13))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func explanation(_ method: GitHubMergeMethod) -> String {
        switch method {
        case .merge: GHL("Keep all commits and add a merge commit.")
        case .squash: GHL("Combine all changes into one commit.")
        case .rebase: GHL("Replay each commit onto the target branch.")
        }
    }
}
