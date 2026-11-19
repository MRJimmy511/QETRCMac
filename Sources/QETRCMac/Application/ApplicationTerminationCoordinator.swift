import Foundation

/// Application scheduling only. E1 remains the sole save/discard/cancel decision
/// authority. No document, history, cached dirty state, or window is owned here.
@MainActor final class ApplicationTerminationCoordinator {
    enum Disposition { case now, later, cancel }
    @MainActor struct Target {
        let windowID: UUID
        let session: DocumentSession
        var identity: Identity { .init(windowID: windowID, sessionID: ObjectIdentifier(session), documentID: session.documentID) }
    }
    struct Identity: Equatable {
        let windowID: UUID
        let sessionID: ObjectIdentifier
        let documentID: UUID
    }
    private final class Round {
        let id = UUID()
        let roster: [Identity]
        let reply: @MainActor (Bool) -> Void
        var grants: [DocumentLeaveAuthorization] = []
        var requests: [UUID: UUID] = [:]
        var pending: UUID?
        var finishing = false
        init(roster: [Identity], reply: @escaping @MainActor (Bool) -> Void) { self.roster = roster; self.reply = reply }
    }
    private let lifecycle: DocumentLifecycleCoordinator
    private let targets: @MainActor () -> [Target]
    private let hasConflict: @MainActor () -> Bool
    private let prepare: @MainActor () -> Bool
    private let activate: @MainActor (UUID) -> Void
    private let schedule: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let reportError: @MainActor (UUID, Error) -> Void
    private let event: @MainActor (String, UUID) -> Void
    private var round: Round?
    var isRunning: Bool { round != nil }

    init(lifecycle: DocumentLifecycleCoordinator, targets: @escaping @MainActor () -> [Target],
         hasConflict: @escaping @MainActor () -> Bool,
         prepare: @escaping @MainActor () -> Bool = { true },
         activate: @escaping @MainActor (UUID) -> Void = { _ in },
         schedule: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { action in DispatchQueue.main.async { action() } },
         reportError: @escaping @MainActor (UUID, Error) -> Void = { _, _ in },
         event: @escaping @MainActor (String, UUID) -> Void = { _, _ in }) {
        self.lifecycle = lifecycle; self.targets = targets; self.hasConflict = hasConflict
        self.prepare = prepare; self.activate = activate; self.schedule = schedule
        self.reportError = reportError; self.event = event
    }

    func requestTermination(reply: @escaping @MainActor (Bool) -> Void) -> Disposition {
        // The original terminateLater owns the only reply. Repeated requests do
        // not acquire another callback or start another queue.
        guard round == nil else { event("quit-joined", round!.id); return .later }
        guard prepare(), !hasConflict() else { return .cancel }
        let current = targets()
        guard current.allSatisfy({ lifecycle.activeRequest(for: $0.windowID) == nil }) else { return .cancel }
        if current.allSatisfy({ !$0.session.isDirty && !$0.session.saveService.hasPendingRequests }) { return .now }
        let started = Round(roster: current.map(\.identity), reply: reply)
        round = started; event("quit-started", started.id)
        schedule { [weak self, weak started] in if let started { self?.advance(started) } }
        return .later
    }

    private func sameRoster(_ expected: [Identity]) -> Bool {
        targets().map(\.identity).sorted { $0.windowID.uuidString < $1.windowID.uuidString } ==
            expected.sorted { $0.windowID.uuidString < $1.windowID.uuidString }
    }
    private func advance(_ current: Round) {
        guard round === current, !current.finishing, current.pending == nil else { return }
        guard !hasConflict(), sameRoster(current.roster) else { finish(current, allowed: false); return }
        if current.grants.count == current.roster.count {
            // One MainActor turn, no window destruction or asynchronous gap.
            let allowed = lifecycle.consumeApplicationExit(current.grants) {
                self.round === current && !self.hasConflict() && self.sameRoster(current.roster)
            }
            finish(current, allowed: allowed)
            return
        }
        let id = current.roster[current.grants.count].windowID
        current.pending = id
        activate(id)
        guard round === current, !hasConflict(), sameRoster(current.roster) else { finish(current, allowed: false); return }
        let submission = lifecycle.requestLeave(windowID: id, intent: .applicationExit) { [weak self, weak current] result in
            guard let self, let current, self.round === current, current.pending == id, !current.finishing else { return }
            switch result {
            case .authorized(let grant):
                current.grants.append(grant); current.pending = nil
                self.schedule { [weak self, weak current] in if let current { self?.advance(current) } }
            case .saveFailed(let error):
                self.reportError(id, error); self.finish(current, allowed: false)
            case .invalidatedDuringSave(_, let outcome):
                if case .failed(let error) = outcome { self.reportError(id, error) }
                self.finish(current, allowed: false)
            default: self.finish(current, allowed: false)
            }
        }
        if round === current {
            switch submission {
            case .started(let requestID), .joined(let requestID): current.requests[id] = requestID
            default: break
            }
        }
    }
    private func finish(_ current: Round, allowed: Bool) {
        guard round === current, !current.finishing else { return }
        current.finishing = true
        for (id, requestID) in current.requests { lifecycle.cancel(windowID: id, requestID: requestID) }
        event(allowed ? "quit-reply-allow" : "quit-reply-cancel", current.id)
        current.reply(allowed)
        if round === current { round = nil }
    }
}
