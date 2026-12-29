import GitHubCore
import SwiftUI

/// Shows what each rule finds before anything leaves GitHub, and clears it once the person says so.
struct GitHubInboxCleanUpView: View {
    private static let previewed = 40

    let inbox: GitHubInbox
    @State private var expanded: GitHubNoiseRule?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let noisy = Dictionary(grouping: inbox.noisy) { inbox.noise[$0.id] }
        let total = inbox.noise.count
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(GHL("Clean Up Inbox")).font(.title3.weight(.semibold))
                Text(GHL("These are only folded away until you clear them. Pinned ones always stay."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(GitHubNoiseRule.allCases) { rule in
                        row(rule, notifications: noisy[rule] ?? [])
                        Divider().padding(.leading, 20)
                    }
                    HStack(spacing: 10) {
                        label(GHL("Clear automatically"), GHL("From now on, clear what these rules find each time the inbox is read."))
                        Spacer(minLength: 8)
                        Toggle(GHL("Clear automatically"), isOn: Binding(get: { inbox.clearsAutomatically }, set: { inbox.setClearsAutomatically($0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Text(GHL("Cleared notifications leave GitHub and cannot be brought back from here."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(GHL("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(GHL("Clear \(total)")) { inbox.clear(inbox.noisy); dismiss() }
                    .buttonStyle(.borderedProminent)
                    .disabled(total == 0 || inbox.clearing != nil)
                    .accessibilityIdentifier("github.inbox.cleanUp.clear")
            }
            .padding(16)
        }
        .frame(width: 520, height: 560)
    }

    private func row(_ rule: GitHubNoiseRule, notifications: [GitHubNotification]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                label(rule.title, rule.explanation)
                Spacer(minLength: 8)
                if !notifications.isEmpty {
                    Button { expanded = expanded == rule ? nil : rule } label: {
                        HStack(spacing: 4) {
                            Text(String(notifications.count)).monospacedDigit()
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(expanded == rule ? 180 : 0))
                        }
                        .font(.system(size: 12)).foregroundStyle(.secondary).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(GHL("Show what it finds"))
                }
                Toggle(rule.title, isOn: Binding(get: { inbox.rules.contains(rule) }, set: { inbox.setRule(rule, enabled: $0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if expanded == rule {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(notifications.prefix(Self.previewed)) { notification in
                        HStack(spacing: 6) {
                            Text(notification.title).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 8)
                            Text(notification.repository).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .trailing)
                        }
                    }
                    if notifications.count > Self.previewed {
                        Text(GHL("and \(notifications.count - Self.previewed) more")).foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .padding(10).background(GitHubPanelStyle.labelFill.opacity(0.7), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("github.inbox.rule.\(rule.rawValue)")
    }

    private func label(_ title: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13, weight: .medium))
            Text(explanation).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What was cleared from this inbox, each still a click away on GitHub.
struct GitHubInboxClearedView: View {
    let inbox: GitHubInbox
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(GHL("Cleared Notifications")).font(.title3.weight(.semibold)).padding(20)
            Divider()
            if inbox.cleared.isEmpty {
                Text(GHL("Nothing cleared yet.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(Array(inbox.cleared.enumerated()), id: \.offset) { _, entry in
                    Button { open(entry.url) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).font(.system(size: 12.5)).lineLimit(1)
                            Text([entry.repository + (entry.number.map { "#\($0)" } ?? ""), entry.rule?.title ?? GHL("Marked as done"),
                                  GitHubDateText.relative(entry.clearedAt)].joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(GHL("Open on GitHub"))
                }
            }
            Divider()
            HStack {
                Button(GHL("Forget These")) { inbox.forgetCleared() }.disabled(inbox.cleared.isEmpty)
                Spacer()
                Button(GHL("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 520, height: 560)
    }
}
