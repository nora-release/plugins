import Hugeicons
import NoraUI
import SwiftUI

// The panel is drawn with Nora.ui. Where SwiftUI has a view of the same name, these say which is meant.
typealias Button = NoraUI.Button
typealias Divider = NoraUI.Divider
typealias Image = SwiftUI.Image
typealias Text = SwiftUI.Text

/// A small icon button of a bar, a row or a card.
struct GitHubIconButton: View {
    let icon: Hugeicon
    let title: String
    var active = false
    let action: () -> Void

    var body: some View {
        ActionIcon(icon: icon, title: title, size: .custom(blockSize: 26, borderRadius: 6, size: 15), active: active, action: action)
    }
}

/// What went wrong, with a way to try again where there is one.
struct GitHubFailure: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        NoraUI.Alert(title: message, type: .error) {
            if let retry { Button(GHL("Retry"), size: .small, action: retry) }
        }
        .textSelection(.enabled)
    }
}

extension View {
    /// A frame round things that belong together, such as a list of checks.
    func githubOutline() -> some View {
        Block(variant: .outlined) { self }
    }
}
