import Foundation
import Synchronization

/// The repositories only the inbox's token reaches, learned as requests are refused, so each is asked of
/// the right token from then on.
public final class GitHubReach: Sendable {
    private let repositories = Mutex<Set<String>>([])
    public init() {}
    func contains(_ repository: String) -> Bool { repositories.withLock { $0.contains(repository) } }
    func insert(_ repository: String) { repositories.withLock { _ = $0.insert(repository) } }
    func remove(_ repository: String) { repositories.withLock { _ = $0.remove(repository) } }
    func removeAll() { repositories.withLock { $0.removeAll() } }
}
