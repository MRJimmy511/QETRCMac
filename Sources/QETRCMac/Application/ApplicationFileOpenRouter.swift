import AppKit

/// Native file-open routing only, not E4 replacement or E5 quit coordination.
/// New files are handed to fresh windows, never forced into a dirty document.
@MainActor final class ApplicationFileOpenRouter {
    static let shared = ApplicationFileOpenRouter(registry: .shared)
    private struct Incoming {
        let id: UUID
        let identity: FileIdentity
        let url: URL
        var windowRequested = false
    }
    private let registry: OpenDocumentRegistry
    private var incoming: [Incoming] = []
    var createWindow: (@MainActor () -> Void)? { didSet { requestWindows() } }
    private(set) var lastFailure: Error?

    init(registry: OpenDocumentRegistry) { self.registry = registry }

    @discardableResult func open(_ url: URL) -> Bool {
        do {
            let identity = try FileIdentity(url)
            for request in incoming {
                switch identity.compare(to: request.identity) {
                case .same: return true
                case .uncertain: throw FileIdentity.IdentityError.unavailable
                case .different: break
                }
            }
            if let owner = try registry.existingOwner(of: url) {
                registry.activate(owner); lastFailure = nil; return true
            }
            let id = try registry.reserveIncomingOpen(url)
            incoming.append(Incoming(id: id, identity: identity, url: url))
            lastFailure = nil
            // At cold launch no scene action exists yet; the initial WindowGroup
            // window will claim the queued request during attachment.
            requestWindows()
            return true
        } catch { lastFailure = error; return false }
    }

    private func requestWindows() {
        while let createWindow, let index = incoming.firstIndex(where: { !$0.windowRequested }) {
            incoming[index].windowRequested = true
            createWindow()
        }
    }

    func windowReady(_ workspace: DiagramWorkspace) {
        guard !incoming.isEmpty else { return }
        let request = incoming.removeFirst()
        registry.releaseIncomingOpen(request.id)
        // Synchronous handoff: Workspace immediately reserves before decoding.
        // Existing dirty confirmation remains authoritative for unusual callers.
        workspace.requestOpen(request.url)
    }
    func cancelIncoming(_ id: UUID) {
        guard let index = incoming.firstIndex(where: { $0.id == id }) else { return }
        incoming.remove(at: index); registry.releaseIncomingOpen(id)
    }
    var pendingRequestIDs: [UUID] { incoming.map(\.id) }
}

/// Add only the file-open selector; E0's termination and close implementations
/// remain byte-for-byte unchanged. Uses the public NSApplicationDelegate API.
extension ApplicationLifecycleBridge {
    @objc func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { ApplicationFileOpenRouter.shared.open(url) }
    }

    @objc func application(_ sender: NSApplication, openFiles filenames: [String]) {
        var accepted = true
        for path in filenames {
            if !ApplicationFileOpenRouter.shared.open(URL(fileURLWithPath: path)) { accepted = false }
        }
        sender.reply(toOpenOrPrint: accepted ? .success : .failure)
    }
}
