import SwiftUI

/// The panel's two pages.
enum GitHubPanelTab: String, CaseIterable {
    case inbox, board

    var title: String { self == .inbox ? GHL("Inbox") : GHL("Board") }
    var icon: GitHubIconKind { self == .inbox ? .inbox : .board }
}

struct GitHubPanelTabs: View {
    @Binding var tab: GitHubPanelTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(GitHubPanelTab.allCases, id: \.self) { value in
                Button { tab = value } label: {
                    HStack(spacing: 6) {
                        GitHubIcon(kind: value.icon, size: 14)
                        Text(value.title)
                    }
                    .font(.system(size: 13, weight: tab == value ? .semibold : .medium))
                    .foregroundStyle(tab == value ? .primary : .secondary)
                    .padding(.horizontal, 9).frame(height: 28)
                    .background(tab == value ? GitHubBoardStyle.labelFill : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == value ? .isSelected : [])
                .accessibilityIdentifier("github.panel.tab.\(value.rawValue)")
            }
        }
        .fixedSize()
    }
}
