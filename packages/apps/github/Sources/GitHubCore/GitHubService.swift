import Foundation
import Observation

@Observable @MainActor
public final class GitHubService {
    public internal(set) var user: GitHubValue?
    public internal(set) var selectedItem: GitHubValue?
    public internal(set) var detail: GitHubValue?
    public internal(set) var sections: [GitHubSection: GitHubSectionState] = [:]
    /// The kind of the item whose details are open.
    public internal(set) var kind: GitHubKind = .issues
    public internal(set) var isLoadingDetail = false
    public internal(set) var isConnecting = false
    /// Whether it is known if an account is connected, which takes GitHub a moment to tell.
    public private(set) var restored = false
    /// Why it could not be told, such as when there is no network.
    public private(set) var restoreError: String?
    public internal(set) var isReady = false
    public internal(set) var error: String?
    public internal(set) var detailError: String?
    /// Whether the details failed because GitHub does not let this connection see them.
    public internal(set) var detailNeedsAccess = false
    /// Whether the account signed in through Nora in the browser, rather than with a token of its own.
    public private(set) var isBrowserSignIn = false
    /// How often an account was connected here; one may be connected again with more access.
    public private(set) var connections = 0
    public internal(set) var deviceAuthorization: GitHubDeviceAuthorization?
    public internal(set) var mergeProposal: GitHubMergeProposal?
    public internal(set) var mergeError: String?
    public internal(set) var commentError: String?
    public internal(set) var commentNotice: String?
    public internal(set) var isPostingComment = false
    public internal(set) var isMerging = false
    /// Pictures GitHub serves, fetched through Nora.
    public private(set) var images: GitHubImages?
    public var onPresentationChange: (@MainActor () async -> Void)?
    public var onUIAction: (@MainActor (String) -> Bool)?
    /// The account's notifications.
    public let inbox: GitHubInbox
    @ObservationIgnored private let credentialCoordinator: GitHubCredentialCoordinator
    @ObservationIgnored private var host: GitHubHostRequest?
    @ObservationIgnored private var session: GitHubSession?
    @ObservationIgnored private var transport: (any GitHubHTTPTransport)?
    @ObservationIgnored var cachedDiff: (String, String)?
    @ObservationIgnored var uncertainComments = Set<String>()
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var detailRevision = 0
    @ObservationIgnored private var loginTask: Task<Void, Never>?

    public init(credentialCoordinator: GitHubCredentialCoordinator = GitHubCredentialCoordinator()) {
        self.credentialCoordinator = credentialCoordinator
        inbox = GitHubInbox()
    }
    public convenience init(request: @escaping GitHubHostRequest, credentialCoordinator: GitHubCredentialCoordinator = GitHubCredentialCoordinator()) {
        self.init(request: request, inbox: GitHubInbox(), credentialCoordinator: credentialCoordinator)
    }
    init(request: @escaping GitHubHostRequest, inbox: GitHubInbox, credentialCoordinator: GitHubCredentialCoordinator = GitHubCredentialCoordinator()) {
        self.credentialCoordinator = credentialCoordinator
        self.inbox = inbox
        configure(request: request)
    }
    public func configure(request: @escaping GitHubHostRequest) {
        host = request
        isReady = true
        if images == nil { images = GitHubImages(request: request) }
        guard session == nil else { return }
        let forwarding: GitHubHostRequest = { [weak self] method, parameters in
            guard let self else { throw GitHubAPIError.unauthenticated }
            return try await self.requestHost(method, parameters)
        }
        let transport = GitHubHostTransport(request: forwarding)
        self.transport = transport
        let session = GitHubSession(store: GitHubHostCredentialStore(request: forwarding), transport: transport, coordinator: credentialCoordinator)
        self.session = session
        inbox.configure(account: .init(login: { [weak self] in self?.user?["login"].string }, credentials: { try await session.activeCredentials() }),
                        transport: transport)
    }
    public func activate() async {
        isReady = true
        await present()
        await restore()
    }
    public func restore() async {
        guard isReady, !restored, !isRestoring, let session else { return }
        isRestoring = true; restoreError = nil
        defer { isRestoring = false }
        do {
            let api = try await session.api()
            let current = epoch
            let value = try await api.currentUser()
            let credentials = try await session.activeCredentials()
            guard epoch == current else { return }
            try validateUser(value)
            isBrowserSignIn = credentials.isBrowserSignIn
            user = value; restored = true
        } catch is CancellationError {} catch GitHubAPIError.unauthenticated, GitHubAPIError.invalidCredential { restored = true } catch { restoreError = error.localizedDescription }
    }
    public func connect() async {
        guard !isConnecting, let transport else { return }
        epoch += 1; loginTask?.cancel()
        isConnecting = true; error = nil
        let current = epoch
        do {
            let login = GitHubDeviceLogin(clientID: GitHubSession.clientID, transport: transport)
            let authorization = try await login.begin()
            guard epoch == current else { return }
            deviceAuthorization = authorization
            try await openURL(authorization.verificationURL)
            loginTask?.cancel()
            loginTask = Task { [weak self] in
                do {
                    let credentials = try await login.wait(for: authorization)
                    try Task.checkCancellation()
                    await self?.finishLogin(credentials, expectedEpoch: current)
                } catch is CancellationError {} catch { self?.error = error.localizedDescription }
                if self?.epoch == current { self?.isConnecting = false; self?.deviceAuthorization = nil }
            }
        } catch { isConnecting = false; self.error = error.localizedDescription }
    }
    public func connectToken(_ token: String) async {
        guard GitHubCredentials.isValidToken(token) else { error = GitHubAPIError.invalidCredential.localizedDescription; return }
        epoch += 1; loginTask?.cancel()
        isConnecting = true
        await finishLogin(GitHubCredentials(token: token), expectedEpoch: epoch)
        isConnecting = false
    }
    private func finishLogin(_ credentials: GitHubCredentials, expectedEpoch: Int) async {
        guard let transport, let session else { return }
        do {
            let value = try await GitHubAPI(token: credentials.token, transport: transport).currentUser()
            try validateUser(value)
            guard epoch == expectedEpoch else { return }
            try await session.replace(credentials)
            guard epoch == expectedEpoch else { return }
            closeDetails(); inbox.reset()
            isBrowserSignIn = credentials.isBrowserSignIn
            user = value; restored = true; error = nil; connections += 1
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    public func disconnect() async {
        epoch += 1; loginTask?.cancel(); loginTask = nil
        user = nil; deviceAuthorization = nil; isConnecting = false
        closeDetails(); inbox.reset()
        do { try await session?.replace(nil) } catch { self.error = error.localizedDescription }
        await present()
    }
    public func apiForCommands() async throws -> GitHubAPI { try await api() }
    public nonisolated static func itemRepository(_ item: GitHubValue) -> String {
        if GitHubAPI.isValidRepository(item["repository"]["full_name"].text) { return item["repository"]["full_name"].text }
        let prefix = "https://api.github.com/repos/"
        let value = item["repository_url"].text
        return value.hasPrefix(prefix) ? String(value.dropFirst(prefix.count)) : ""
    }
    public nonisolated static func itemKey(_ item: GitHubValue) -> String { itemRepository(item).lowercased() + "/" + String(item["number"].int ?? 0) }
    public func closeDetails() {
        cachedDiff = nil; detailRevision += 1; selectedItem = nil; detail = nil; sections = [:]; detailError = nil; detailNeedsAccess = false
        isLoadingDetail = false; mergeProposal = nil; mergeError = nil; commentError = nil; commentNotice = nil
    }
    public func dismissError() { error = nil }
    /// Closes the details and tells Nora's toolbar.
    public func dismissDetails() async {
        guard selectedItem != nil else { return }
        closeDetails(); await present()
    }
    @discardableResult
    public func performPanelAction(_ action: String) async -> Bool {
        switch action {
        case "handoff": guard detail != nil else { return false }; await handToNora(); return true
        case "closeDetails":
            if onUIAction?(action) == true { return true }
            guard selectedItem != nil else { return false }
            await dismissDetails(); return true
        default: return onUIAction?(action) ?? false
        }
    }
    public func openURL(_ url: URL) async throws {
        guard let host, url.scheme == "https", url.user == nil, url.password == nil else { throw GitHubAPIError.invalidResponse }
        _ = try await host("browser.open", .object(["url": .string(url.absoluteString)]))
    }
    /// Opens where the person changes what this connection reaches: Nora's page among the apps they authorized,
    /// with the organizations that have to let it in, or their own tokens.
    public func manageAccess() async {
        let page = isBrowserSignIn ? "https://github.com/settings/connections/applications/" + GitHubSession.clientID : "https://github.com/settings/tokens"
        do { try await openURL(URL(string: page)!) } catch { self.error = error.localizedDescription }
    }
    public func handToNora() async {
        guard let detail, let host else { return }
        let repo = Self.itemRepository(detail), number = detail["number"].int ?? 0
        var text = "GitHub \(repo) #\(number): \(detail["title"].text)\n\(detail["html_url"].text)\n\n\(detail["body"].text)"
        for section in GitHubSection.allCases where section != .repository {
            let rows = sections[section]?.items ?? []
            if !rows.isEmpty {
                text += "\n\n\(section.rawValue):\n" + rows.map { $0["body"].string ?? $0["name"].string ?? $0["commit"]["message"].string ?? $0["event"].text }.joined(separator: "\n")
            }
        }
        do { _ = try await host("chat.openDraft", .object(["title": .string(Self.boundedUTF8(detail["title"].text, maximumBytes: 256)), "prompt": .string("Review this GitHub item and help complete the requested work."), "context": .string(Self.boundedUTF8(text, maximumBytes: 128 * 1024)), "sourceURL": detail["html_url"]])) }
        catch { self.error = error.localizedDescription }
    }
    nonisolated static func boundedUTF8(_ value: String, maximumBytes: Int) -> String {
        var bytes = Array(value.utf8.prefix(maximumBytes))
        while !bytes.isEmpty {
            if let result = String(bytes: bytes, encoding: .utf8) { return result }
            bytes.removeLast()
        }
        return ""
    }
    private func requestHost(_ method: String, _ parameters: GitHubValue) async throws -> GitHubValue {
        guard let host else { throw GitHubAPIError.unauthenticated }
        return try await host(method, parameters)
    }
    func present() async { await onPresentationChange?() }
    func validateUser(_ user: GitHubValue) throws {
        guard let login = user["login"].string, !login.isEmpty, login.utf8.count <= 100,
              login.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }) else { throw GitHubAPIError.invalidResponse }
    }
    func api() async throws -> GitHubAPI {
        guard let session else { throw GitHubAPIError.unauthenticated }
        return try await session.api()
    }
    public func canRead(repository: String) async -> Bool {
        guard GitHubAPI.isValidRepository(repository), let api = try? await api() else { return false }
        return await (try? api.request(path: "/repos/\(repository)")) != nil
    }
    func currentDetailRevision() -> Int { detailRevision }
    func isCurrentDetail(_ revision: Int, key: String) -> Bool { detailRevision == revision && detail.map(Self.itemKey) == key }
}
