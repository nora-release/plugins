import AppKit
import SwiftUI

/// The panel's colors, matched to Nora's window in dark and light appearance.
enum GitHubPanelStyle {
    static let background = appearanceColor(dark: rgb(0x1B1B1B), light: rgb(0xF6F6F5))
    static let card = appearanceColor(dark: rgb(0x242424), light: .white)
    static let cardBorder = appearanceColor(dark: NSColor(white: 1, alpha: 0.06), light: NSColor(white: 0, alpha: 0.08))
    static let control = appearanceColor(dark: rgb(0x242424), light: .white)
    static let controlBorder = appearanceColor(dark: NSColor(white: 1, alpha: 0.07), light: NSColor(white: 0, alpha: 0.1))
    static let selectedSegment = appearanceColor(dark: rgb(0x3A3A3A), light: .white)
    static let labelFill = appearanceColor(dark: rgb(0x2E2E2E), light: rgb(0xF0F0EF))
    static let selectedRow = appearanceColor(dark: rgb(0x333333), light: rgb(0xE9E9E7))
    static let divider = appearanceColor(dark: NSColor(white: 1, alpha: 0.07), light: NSColor(white: 0, alpha: 0.08))
    static let detail = appearanceColor(dark: rgb(0x1F1F1F), light: .white)
    /// Open issues and pull requests, as GitHub marks them.
    static let open = appearanceColor(dark: rgb(0x5FCF80), light: rgb(0x1A7F37))

    /// The color a repository's tile takes, the same for it every time.
    static func tint(for repository: String) -> Color {
        let tints: [UInt32] = [0x9EC5FF, 0x8FD9A8, 0xF19CCF, 0xF5C06E, 0xB8A3F5, 0x7FD6D0]
        let hash = repository.lowercased().unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return Color(nsColor: rgb(tints[Int(hash % UInt32(tints.count))]))
    }

    static func appearanceColor(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    static func rgb(_ value: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
