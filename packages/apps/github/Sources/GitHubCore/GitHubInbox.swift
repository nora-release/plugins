import Foundation
import Observation

/// How far clearing many notifications has come. GitHub takes them one at a time.
public struct GitHubClearing: Equatable, Sendable {
    public let total: Int
    public internal(set) var done = 0
}

/// The person's GitHub notifications, with the noise among them told apart: the issues and pull requests that
/// are open, read or not, and whatever else is unread, until they are done.
///
/// GitHub refuses the account's own sign-in here, which belongs to a GitHub App, so the inbox reads with
/// a classic token of the same account unless that is what the account signed in with.
@Observable @MainActor
public final class GitHubInbox {
    public enum Access: Sendable { case unknown, needsToken, granted }

    /// What the inbox needs from the account it belongs to.
    struct Account {
        let login: @MainActor () -> String?
        let credentials: @MainActor () async throws -> GitHubCredentials
    }

    private static let pageLimit = 60
    private static let pagesAtOnce = 8
    /// GitHub allows some 180 deletions a minute before it turns requests away.
    private static let clearingPause = Duration.milliseconds(350)
    /// Threads read or cleared elsewhere only go with a full reload.
    private static let reloadInterval: TimeInterval = 15 * 60

    public private(set) var access = Access.unknown
    /// The newest first.
    public private(set) var notifications: [GitHubNotification] = []
    /// Every thread GitHub lists, with those that were read and are over, or done.
    private var threads: [GitHubNotification] = []
    public private(set) var states: [String: GitHubThreadState] = [:]
    /// The rule each noisy notification matches, by its id. A pinned one is never noise.
    public private(set) var noise: [String: GitHubNoiseRule] = [:]
    public private(set) var isLoading = false
    public private(set) var isConnecting = false
    public private(set) var clearing: GitHubClearing?
    public internal(set) var error: String?
    private var memory = GitHubInboxMemory()
    /// The threads GitHub was asked about and does not show to either token.
    private var unseen: Set<String> = []

    @ObservationIgnored private var account: Account?
    @ObservationIgnored private var store: (any GitHubCredentialStore)?
    @ObservationIgnored private var transport: (any GitHubHTTPTransport)?
    @ObservationIgnored private let storage: any GitHubInboxStorage
    @ObservationIgnored private let pause: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var login: String?
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var lastModified: String?
    @ObservationIgnored private var pollInterval: TimeInterval = 60
    @ObservationIgnored private var loadedAt: Date?
    /// When each thread's state was read, as the update it was read for.
    @ObservationIgnored private var stateVersions: [String: Date] = [:]
    /// What was just cleared: GitHub may still list it for a moment.
    @ObservationIgnored private var gone: [String: Date] = [:]
    @ObservationIgnored private var clearingTask: Task<Void, Never>?

    init(storage: any GitHubInboxStorage = GitHubInboxDefaults(),
         pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.storage = storage
        self.pause = pause
    }

    func configure(account: Account, store: any GitHubCredentialStore, transport: any GitHubHTTPTransport) {
        self.account = account; self.store = store; self.transport = transport
    }

    // MARK: Connecting

    /// Reads the inbox for the first time, or finds that it needs a token.
    public func activate() async {
        guard access == .unknown, let current = account?.login() else { return }
        if login != current { reset(); login = current; restoreMemory() }
        await refresh()
    }

    /// Connects with a classic token of the same account.
    public func connect(token: String) async {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines), current = epoch
        guard !isConnecting, let transport, let store, let login = account?.login() else { return }
        guard GitHubCredentials.isValidToken(token) else { error = GitHubAPIError.invalidCredential.localizedDescription; return }
        let credentials = GitHubCredentials(token: token)
        guard credentials.canReadNotifications else {
            error = GHC("GitHub only shows notifications to a classic token, which starts with ghp_."); return
        }
        isConnecting = true; error = nil
        defer { isConnecting = false }
        do {
            let api = GitHubAPI(token: token, transport: transport)
            let owner = try await api.currentUser()["login"].text
            guard owner.caseInsensitiveCompare(login) == .orderedSame else {
                error = GHC("This token belongs to \(owner). Use one from \(login), the connected account."); return
            }
            _ = try await api.notifications()
            guard epoch == current else { return }
            try await store.save(credentials)
            guard epoch == current else { return }
            access = .unknown
            await activate()
        } catch is CancellationError {} catch GitHubAPIError.forbidden, GitHubAPIError.notFound {
            error = GHC("This token cannot read notifications. Create one with the notifications scope.")
        } catch { self.error = error.localizedDescription }
    }

    /// Forgets the token and everything read with it. Pins and rules stay for the next time.
    public func disconnect() async {
        reset()
        do { try await store?.remove() } catch { self.error = error.localizedDescription }
    }

    func api() async throws -> GitHubAPI {
        guard let account, let store, let transport else { throw GitHubAPIError.unauthenticated }
        if let saved = try await store.load() { return GitHubAPI(token: saved.token, transport: transport) }
        let connection = try await account.credentials()
        guard connection.canReadNotifications else { throw GitHubAPIError.notificationsNotConnected }
        return GitHubAPI(token: connection.token, transport: transport)
    }

    /// The token the inbox was given for itself, if any.
    func savedToken() async -> String? { try? await store?.load()?.token }

    private func reset() {
        epoch += 1
        clearingTask?.cancel(); clearingTask = nil; clearing = nil
        access = .unknown; notifications = []; threads = []; states = [:]; noise = [:]; unseen = []; error = nil; isLoading = false
        login = nil; memory = GitHubInboxMemory(); lastModified = nil; loadedAt = nil; stateVersions = [:]; gone = [:]
    }

    // MARK: Reading

    /// Reads the whole inbox again.
    public func refresh() async {
        error = nil
        await reload(quietly: false)
    }

    private func reload(quietly: Bool) async {
        guard !isLoading, login != nil else { return }
        let current = epoch
        isLoading = true
        defer { if epoch == current { isLoading = false } }
        do {
            let api = try await api()
            guard let first = try await api.notifications(all: true), epoch == current else { return }
            access = .granted
            // One that was open may be over by now, which GitHub sends no notification of to who ended it.
            for (key, state) in states where !state.isFinished { stateVersions[key] = nil }
            // The first page shows as soon as it is known what is open in it; GitHub takes seconds for each.
            let early = threads.isEmpty ? Task { await settle(first.notifications) } : nil
            defer { early?.cancel() }
            var all = first.notifications
            let last = min(first.pageCount, Self.pageLimit)
            for start in stride(from: 2, through: last, by: Self.pagesAtOnce) {
                all += try await Self.pages(start ... min(start + Self.pagesAtOnce - 1, last), of: api)
                guard epoch == current else { return }
            }
            let pinned = try await pinnedElsewhere(all, of: api)
            guard epoch == current else { return }
            lastModified = first.lastModified; pollInterval = first.pollInterval; loadedAt = Date(); error = nil
            forgetDone(notIn: all)
            await early?.value
            guard epoch == current else { return }
            await settle(all + pinned)
            clearAutomatically()
        } catch is CancellationError {} catch { if epoch == current { fail(error, quietly: quietly) } }
    }

    /// The pinned threads too old for GitHub's list. They stay here until unpinned or done; one GitHub no
    /// longer has loses its pin.
    private func pinnedElsewhere(_ listed: [GitHubNotification], of api: GitHubAPI) async throws -> [GitHubNotification] {
        let current = epoch
        var found: [GitHubNotification] = []
        for id in memory.pinned.subtracting(listed.map(\.id)).sorted() {
            let notification = try await api.notification(id)
            guard epoch == current else { return [] }
            if let notification { found.append(notification) } else { memory.pinned.remove(id); saveMemory() }
        }
        return found
    }

    private nonisolated static func pages(_ range: ClosedRange<Int>, of api: GitHubAPI) async throws -> [GitHubNotification] {
        try await withThrowingTaskGroup(of: (Int, [GitHubNotification]).self) { group in
            for page in range { group.addTask { (page, try await api.notifications(page: page, all: true)?.notifications ?? []) } }
            var pages: [Int: [GitHubNotification]] = [:]
            for try await (page, notifications) in group { pages[page] = notifications }
            return range.flatMap { pages[$0] ?? [] }
        }
    }

    /// Looks for new notifications as often as GitHub allows, for as long as the inbox is on screen.
    public func follow() async {
        while !Task.isCancelled {
            do { try await pause(.seconds(pollInterval)) } catch { return }
            await poll()
        }
    }

    /// Looks once. A connection that drops for a moment is not worth a word: it looks again soon.
    func poll() async {
        guard access == .granted, !isLoading, clearing == nil else { return }
        guard let loadedAt, Date().timeIntervalSince(loadedAt) < Self.reloadInterval else { return await reload(quietly: loadedAt != nil) }
        let current = epoch
        do {
            let api = try await api()
            let answer = try await api.notifications(all: true, modifiedSince: lastModified)
            guard epoch == current else { return }
            error = nil
            guard let first = answer else { return }
            lastModified = first.lastModified; pollInterval = first.pollInterval
            var fresh = first.notifications, page = 1
            // The newest come first, so the first page without news ends the search.
            while hasNews(fresh.suffix(GitHubAPI.notificationsPerPage)), page < min(first.pageCount, Self.pageLimit) {
                page += 1
                guard let next = try await api.notifications(page: page, all: true), epoch == current else { return }
                fresh += next.notifications
            }
            await settle(fresh + threads)
            clearAutomatically()
        } catch is CancellationError {} catch { if epoch == current { fail(error, quietly: true) } }
    }

    private func hasNews(_ page: some Collection<GitHubNotification>) -> Bool {
        let known = Dictionary(threads.map { ($0.id, $0.updatedAt) }) { first, _ in first }
        return !page.isEmpty && page.allSatisfy { known[$0.id] != $0.updatedAt }
    }

    /// Replaces the threads, the first of two rows for one winning, without what was just cleared.
    private func show(_ list: [GitHubNotification]) {
        hold(list)
        arrange()
    }

    /// Replaces the threads once it is known how they stand, so that none shows as open that is not.
    private func settle(_ list: [GitHubNotification]) async {
        let current = epoch
        hold(list)
        await loadStates()
        if epoch == current { arrange() }
    }

    private func hold(_ list: [GitHubNotification]) {
        var seen = Set<String>()
        threads = list.filter { gone[$0.id] != $0.updatedAt && seen.insert($0.id).inserted }.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Picks what to list of the threads, and finds the noise in it.
    private func arrange() {
        notifications = threads.filter { thread in
            if thread.isUnread || memory.pinned.contains(thread.id) { return true }
            return thread.threadKey.flatMap { states[$0] }?.isFinished == false && !memory.isDone(thread)
        }
        noise = GitHubNoiseFilter(rules: memory.rules).matches(notifications.filter { !memory.pinned.contains($0.id) }, states: states)
    }

    /// A thread by its id, which may have left the list since, as a pull request does that was merged.
    public func thread(_ id: String) -> GitHubNotification? { threads.first { $0.id == id } }

    private func forgetDone(notIn listed: [GitHubNotification]) {
        guard let done = memory.done else { return }
        let ids = Set(listed.map(\.id)), kept = done.filter { ids.contains($0.key) }
        if kept.count < done.count { memory.done = kept; saveMemory() }
    }

    /// Reads how the issues and pull requests stand: with the account's connection, which sees the private
    /// repositories it was given, then with the inbox's token for the rest. Without this only the rules that
    /// need it go unmatched, so a failure is not worth an error.
    private func loadStates() async {
        let current = epoch
        let changed = threads.filter { notification in notification.threadKey.map { stateVersions[$0] != notification.updatedAt } ?? false }
        guard !changed.isEmpty, let account, let transport else { return }
        var missing = changed, answered = false
        for source in [{ try await GitHubAPI(token: account.credentials().token, transport: transport) }, api] as [@MainActor () async throws -> GitHubAPI] {
            guard !missing.isEmpty, let api = try? await source() else { continue }
            let threads = missing.compactMap { notification in notification.number.map { (repository: notification.repository, number: $0) } }
            guard let found = try? await api.threadStates(threads) else { continue }
            guard epoch == current else { return }
            answered = true
            for notification in missing {
                guard let key = notification.threadKey, let state = found[key] else { continue }
                states[key] = state
                stateVersions[key] = notification.updatedAt
            }
            missing.removeAll { $0.threadKey.map { found[$0] != nil } ?? true }
        }
        if answered { unseen = Set(missing.compactMap(\.threadKey)) }
    }

    /// Asks again about the threads GitHub did not show, as after the person gave access to more.
    public func readMissingStates() async { await settle(threads) }

    /// The private repositories whose issues and pull requests neither token can see.
    public var hiddenRepositories: [String] {
        Set(threads.filter { $0.isPrivate && $0.threadKey.map(unseen.contains) == true }.map(\.repository)).sorted()
    }

    public var showsAccessNotice: Bool { memory.hidesAccessNotice != true && !hiddenRepositories.isEmpty }
    public func hideAccessNotice() { memory.hidesAccessNotice = true; saveMemory() }

    /// Shows a pull request merged here as such, without waiting for GitHub to tell.
    func markMerged(repository: String, number: Int) {
        let key = GitHubNotification.threadKey(repository: repository, number: number), state = states[key]
        states[key] = GitHubThreadState(status: .merged, author: state?.author ?? "", isBot: state?.isBot ?? false)
        arrange()
    }

    private func fail(_ error: any Error, quietly: Bool = false) {
        if quietly, [.networkUnavailable, .serverUnavailable].contains(error as? GitHubAPIError) { return }
        switch error as? GitHubAPIError {
        case .notificationsNotConnected: access = .needsToken
        case .unauthenticated, .forbidden:
            access = .needsToken
            self.error = GHC("GitHub no longer accepts the inbox's token. Add a new one.")
        default: self.error = error.localizedDescription
        }
    }

    // MARK: Pins and rules

    public var rules: Set<GitHubNoiseRule> { memory.rules }
    /// Whether what matches a rule goes on its own, each time the inbox is read.
    public var clearsAutomatically: Bool { memory.clearsAutomatically }
    /// What was cleared from here, the latest first.
    public var cleared: [GitHubClearedNotification] { memory.cleared }

    public func isPinned(_ id: String) -> Bool { memory.pinned.contains(id) }

    public func togglePin(_ id: String) {
        if memory.pinned.remove(id) == nil { memory.pinned.insert(id) }
        saveMemory(); arrange()
    }

    public func setRule(_ rule: GitHubNoiseRule, enabled: Bool) {
        if enabled { memory.rules.insert(rule) } else { memory.rules.remove(rule) }
        saveMemory(); arrange()
    }

    public func setClearsAutomatically(_ enabled: Bool) {
        memory.clearsAutomatically = enabled
        saveMemory()
    }

    public func forgetCleared() { memory.cleared = []; saveMemory() }

    private func restoreMemory() {
        guard let login, let data = storage.data(for: login.lowercased()),
              let saved = try? JSONDecoder().decode(GitHubInboxMemory.self, from: data) else { return }
        memory = saved
    }

    private func saveMemory() {
        guard let login else { return }
        storage.set(try? JSONEncoder().encode(memory), for: login.lowercased())
    }

    // MARK: Clearing

    /// Takes one thread off the inbox. It goes at once and comes back if GitHub refuses.
    public func markDone(_ id: String) async {
        await take(id) { try await $0.markNotificationDone(id) }
    }

    /// Stops all further notifications of a thread and takes it off the inbox.
    public func mute(_ id: String) async {
        await take(id) { api in
            try await api.muteNotificationThread(id)
            try await api.markNotificationDone(id)
        }
    }

    private func take(_ id: String, _ change: (GitHubAPI) async throws -> Void) async {
        guard let notification = thread(id) else { return }
        let current = epoch, wasPinned = memory.pinned.contains(id)
        error = nil
        remove(notification)
        do {
            try await change(try await api())
            guard epoch == current else { return }
            memory.record(notification, rule: nil)
            saveMemory()
        } catch {
            guard epoch == current else { return }
            gone[id] = nil
            if wasPinned { memory.pinned.insert(id) }
            show(threads + [notification])
            if !(error is CancellationError) { fail(error) }
        }
    }

    /// Clears these threads one after another, leaving out any that is pinned or changed meanwhile.
    public func clear(_ targets: [GitHubNotification]) {
        guard clearing == nil, !targets.isEmpty else { return }
        let rules = noise
        clearing = GitHubClearing(total: targets.count)
        error = nil
        clearingTask = Task { [weak self] in await self?.run(targets, rules: rules) }
    }

    public func stopClearing() { clearingTask?.cancel() }

    /// Everything that matches a rule in use.
    public var noisy: [GitHubNotification] { notifications.filter { noise[$0.id] != nil } }

    private func clearAutomatically() {
        guard memory.clearsAutomatically else { return }
        clear(noisy)
    }

    private func run(_ targets: [GitHubNotification], rules: [String: GitHubNoiseRule]) async {
        let current = epoch
        defer { if epoch == current { clearing = nil; clearingTask = nil; saveMemory() } }
        do {
            let api = try await api()
            for (index, target) in targets.enumerated() {
                if index > 0 { try await pause(Self.clearingPause) }
                try Task.checkCancellation()
                guard epoch == current else { return }
                if thread(target.id)?.updatedAt == target.updatedAt, !memory.pinned.contains(target.id) {
                    try await api.markNotificationDone(target.id)
                    guard epoch == current else { return }
                    remove(target)
                    memory.record(target, rule: rules[target.id])
                }
                clearing?.done = index + 1
            }
        } catch is CancellationError {} catch { if epoch == current { fail(error) } }
    }

    private func remove(_ notification: GitHubNotification) {
        gone[notification.id] = notification.updatedAt
        threads.removeAll { $0.id == notification.id }
        notifications.removeAll { $0.id == notification.id }
        memory.pinned.remove(notification.id)
        noise[notification.id] = nil
    }

    /// Drops threads the agent marked done, which this list still shows.
    public func forget(_ ids: [String]) {
        for id in ids {
            // One this list has not read yet is not to appear in it later.
            memory.done = (memory.done ?? [:]).merging([id: thread(id)?.updatedAt ?? Date()]) { max($0, $1) }
            if let notification = thread(id) { remove(notification) }
        }
        saveMemory()
    }
}
