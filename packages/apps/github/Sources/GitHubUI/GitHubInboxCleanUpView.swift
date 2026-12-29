import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

/// Shows what each rule finds before anything leaves GitHub, and clears it once the person says so.
struct GitHubInboxCleanUpDialog: View {
    let inbox: GitHubInbox
    @Binding var isOpen: Bool

    var body: some View {
        let total = inbox.noise.count
        Modal(
            open: isOpen, title: GHL("Clean Up Inbox"), width: 540, okText: GHL("Clear \(total)"), cancelText: GHL("Close"),
            okDisabled: total == 0 || inbox.clearing != nil,
            onOk: { inbox.clear(inbox.noisy); isOpen = false }, onCancel: { isOpen = false }
        ) {
            GitHubInboxCleanUpView(inbox: inbox)
        }
    }
}

struct GitHubInboxCleanUpView: View {
    private static let previewed = 40

    let inbox: GitHubInbox
    @State private var expanded: GitHubNoiseRule?

    var body: some View {
        let noisy = Dictionary(grouping: inbox.noisy) { inbox.noise[$0.id] }
        VStack(alignment: .leading, spacing: 0) {
            Text(GHL("These are only folded away until you clear them. Pinned ones always stay."))
                .font(.app(size: 13)).foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            ForEach(GitHubNoiseRule.allCases) { rule in
                row(rule, notifications: noisy[rule] ?? [])
                Divider()
            }
            setting(GHL("Clear automatically"), GHL("From now on, clear what these rules find each time the inbox is read."),
                    isOn: Binding(get: { inbox.clearsAutomatically }, set: { inbox.setClearsAutomatically($0) })) { EmptyView() }
            NoraUI.Alert(description: GHL("Cleared notifications leave GitHub and cannot be brought back from here."), type: .warning)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ rule: GitHubNoiseRule, notifications: [GitHubNotification]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            setting(rule.title, rule.explanation, isOn: Binding(get: { inbox.rules.contains(rule) }, set: { inbox.setRule(rule, enabled: $0) })) {
                if !notifications.isEmpty {
                    Button(String(notifications.count), variant: .text, size: .small, icon: expanded == rule ? .arrowUp01 : .arrowDown01, iconPosition: .end) {
                        expanded = expanded == rule ? nil : rule
                    }
                    .tooltip(GHL("Show what it finds"))
                }
            }
            if expanded == rule { found(notifications).padding(.bottom, 12) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("github.inbox.rule.\(rule.rawValue)")
    }

    private func found(_ notifications: [GitHubNotification]) -> some View {
        Block(variant: .filled, gap: 5, padding: 10) {
            ForEach(notifications.prefix(Self.previewed)) { notification in
                HStack(spacing: 6) {
                    Text(notification.title).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(notification.repository).foregroundStyle(.textTertiary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .trailing)
                }
            }
            if notifications.count > Self.previewed {
                Text(GHL("and \(notifications.count - Self.previewed) more")).foregroundStyle(.textTertiary)
            }
        }
        .font(.app(size: 12)).foregroundStyle(.textSecondary)
    }

    private func setting(_ title: String, _ explanation: String, isOn: Binding<Bool>, @ViewBuilder extra: () -> some View) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(size: 13, weight: .medium))
                Text(explanation).font(.app(size: 12)).foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            extra()
            Switch(isOn: isOn, size: .small).accessibilityLabel(title)
        }
        .padding(.vertical, 12)
    }
}

/// What was cleared from this inbox, each still a click away on GitHub.
struct GitHubInboxClearedDialog: View {
    let inbox: GitHubInbox
    @Binding var isOpen: Bool
    let open: (URL) -> Void

    var body: some View {
        Modal(
            open: isOpen, title: GHL("Cleared Notifications"), width: 540, cancelText: GHL("Close"),
            onCancel: { isOpen = false },
            content: { GitHubInboxClearedView(inbox: inbox, open: open) },
            footer: { buttons in
                Button(GHL("Forget These"), disabled: inbox.cleared.isEmpty) { inbox.forgetCleared() }
                Spacer(minLength: 0)
                buttons.cancel
            }
        )
    }
}

struct GitHubInboxClearedView: View {
    let inbox: GitHubInbox
    let open: (URL) -> Void

    var body: some View {
        if inbox.cleared.isEmpty {
            Empty(GHL("Nothing cleared yet."), icon: .clock04).frame(maxWidth: .infinity).padding(.vertical, 40)
        } else {
            LazyVStack(spacing: 2) {
                ForEach(Array(inbox.cleared.enumerated()), id: \.offset) { index, entry in
                    ListRow(ListItem(key: String(index), label: entry.title, description: details(entry), icon: .linkSquare02, onClick: { _ in open(entry.url) }), compact: true)
                }
            }
        }
    }

    private func details(_ entry: GitHubClearedNotification) -> String {
        [entry.repository + (entry.number.map { "#\($0)" } ?? ""), entry.rule?.title ?? GHL("Marked as done"),
         GitHubDateText.relative(entry.clearedAt)].joined(separator: " · ")
    }
}
