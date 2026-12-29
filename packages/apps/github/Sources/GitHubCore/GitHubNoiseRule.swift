import Foundation

/// A kind of notification nobody needs to read. Matching one never changes anything on GitHub by itself:
/// the inbox folds what matches away, and clears it once the person says so.
public enum GitHubNoiseRule: String, Codable, CaseIterable, Sendable, Identifiable {
    case checks, finished, dependencyBots, pushes, olderReleases

    public var id: Self { self }

    public var title: String {
        switch self {
        case .checks: GHC("Workflow runs")
        case .finished: GHC("Closed or merged")
        case .dependencyBots: GHC("Dependency updates")
        case .pushes: GHC("New commits only")
        case .olderReleases: GHC("Older releases")
        }
    }

    public var explanation: String {
        switch self {
        case .checks: GHC("Finished, failed and cancelled GitHub Actions runs.")
        case .finished: GHC("Issues and pull requests that are over. Ones that mention you stay.")
        case .dependencyBots: GHC("Pull requests by Renovate and Dependabot you take no part in.")
        case .pushes: GHC("Pull requests you watch and have read, with new commits and no new comment.")
        case .olderReleases: GHC("Releases with a newer one from the same repository in the inbox.")
        }
    }
}

/// Finds the noise among notifications.
public struct GitHubNoiseFilter: Sendable {
    private static let dependencyBots: Set<String> = ["renovate", "dependabot", "dependabot-preview"]
    private let rules: Set<GitHubNoiseRule>

    public init(rules: Set<GitHubNoiseRule>) { self.rules = rules }

    /// The rule each noisy notification matches, by its id. `states` is by thread key.
    public func matches(_ notifications: [GitHubNotification], states: [String: GitHubThreadState]) -> [String: GitHubNoiseRule] {
        var matches: [String: GitHubNoiseRule] = [:]
        for notification in notifications {
            matches[notification.id] = rule(for: notification, state: notification.threadKey.flatMap { states[$0] })
        }
        if rules.contains(.olderReleases) {
            for id in Self.olderReleases(notifications) { matches[id] = .olderReleases }
        }
        return matches
    }

    private func rule(for notification: GitHubNotification, state: GitHubThreadState?) -> GitHubNoiseRule? {
        if rules.contains(.checks), notification.kind == .checks, notification.reason != "approval_requested" { return .checks }
        if rules.contains(.finished), state?.isFinished == true, !["mention", "team_mention"].contains(notification.reason) { return .finished }
        guard notification.kind == .pullRequest, !notification.isParticipating else { return nil }
        if rules.contains(.dependencyBots), Self.isDependencyUpdate(notification, state: state) { return .dependencyBots }
        if rules.contains(.pushes), notification.isUnread, notification.reason == "subscribed", notification.lastReadAt != nil, !notification.hasComment { return .pushes }
        return nil
    }

    private static func isDependencyUpdate(_ notification: GitHubNotification, state: GitHubThreadState?) -> Bool {
        if let author = state?.author.lowercased(), dependencyBots.contains(author.replacingOccurrences(of: "[bot]", with: "")) { return true }
        return notification.title.range(of: #"^(chore|build|fix)\((deps|deps-dev)\): (update|bump)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Releases another one in the list makes old news. Packages released from one repository are told
    /// apart by what comes before the version.
    private static func olderReleases(_ notifications: [GitHubNotification]) -> [String] {
        let releases = notifications.compactMap { notification -> (id: String, line: String, version: GitHubReleaseVersion)? in
            guard notification.kind == .release, let version = GitHubReleaseVersion(title: notification.title) else { return nil }
            return (notification.id, notification.repository.lowercased() + " " + version.package, version)
        }
        return Dictionary(grouping: releases, by: \.line).values.flatMap { line in
            line.filter { release in line.contains { $0.version.replaces(release.version) } }.map(\.id)
        }
    }
}

/// The version a release's title names, such as `v1.4.0`, `@scope/pkg@2.0.0-beta.1` or `Nora 0.2.0`.
struct GitHubReleaseVersion: Equatable {
    let package: String
    let numbers: [Int]
    let isPrerelease: Bool

    init?(title: String) {
        guard let match = title.firstMatch(of: #/(\d+)\.(\d+)(?:\.(\d+))?(-[0-9A-Za-z][0-9A-Za-z.\-]*)?/#),
              let major = Int(match.1), let minor = Int(match.2) else { return nil }
        let patch = match.3.map { Int($0) } ?? 0
        guard let patch else { return nil }
        numbers = [major, minor, patch]
        isPrerelease = match.4 != nil
        var name = title[..<match.range.lowerBound].lowercased()
        if name.hasSuffix("v") { name.removeLast() }
        package = name.trimmingCharacters(in: CharacterSet(charactersIn: " @/-_:"))
    }

    /// Whether someone on the other version has this one to read about instead. A prerelease never
    /// replaces a stable release.
    func replaces(_ other: Self) -> Bool {
        if isPrerelease, !other.isPrerelease { return false }
        if numbers == other.numbers { return other.isPrerelease && !isPrerelease }
        return other.numbers.lexicographicallyPrecedes(numbers)
    }
}
