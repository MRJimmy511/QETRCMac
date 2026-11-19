import Foundation

/// The E1 decision authority. No document value, dirty flag, history, native
/// window or global quit queue is stored here. Not connected to E0 event handlers.
@MainActor final class DocumentLifecycleCoordinator {
    typealias Completion = @MainActor (DocumentLifecycleResult) -> Void
    private final class Entry {
        weak var session: DocumentSession?
        var request: DocumentLifecycleRequest
        var completions: [Completion]
        var authorization: DocumentLeaveAuthorization?
        init(session: DocumentSession, request: DocumentLifecycleRequest, completion: @escaping Completion) {
            self.session = session; self.request = request; completions = [completion]
        }
    }
    private let prompt: any DocumentLifecyclePrompting
    private let saver: any DocumentLifecycleSaving
    private let executor: any DocumentLifecycleExecuting
    private let hasConflictingOperation: @MainActor (DocumentSession) -> Bool
    private var entries: [UUID: Entry] = [:]

    init(prompt: any DocumentLifecyclePrompting, saver: any DocumentLifecycleSaving,
         executor: any DocumentLifecycleExecuting,
         hasConflictingOperation: @escaping @MainActor (DocumentSession) -> Bool = { $0.fileRegistry.hasConflictingOperation($0) }) {
        self.prompt = prompt; self.saver = saver; self.executor = executor
        self.hasConflictingOperation = hasConflictingOperation
    }

    func activeRequest(for windowID: UUID) -> DocumentLifecycleRequest? { entries[windowID]?.request }

    @discardableResult
    func requestLeave(windowID: UUID, intent: DocumentLifecycleIntent,
                      completion: @escaping Completion) -> DocumentLifecycleSubmission {
        if let existing = entries[windowID] {
            if let reason = invalidation(for: existing) {
                finish(existing, .invalidated(reason))
                // Completion/dismissal can reenter; resolve the current entry again.
                return requestLeave(windowID: windowID, intent: intent, completion: completion)
            }
            guard existing.request.intent == intent else {
                completion(.denied(.conflictingIntent(activeRequestID: existing.request.id)))
                return .conflict(activeRequestID: existing.request.id)
            }
            if let authorization = existing.authorization { completion(.authorized(authorization)) }
            else { existing.completions.append(completion) }
            return .joined(existing.request.id)
        }
        guard let session = executor.session(for: windowID) else {
            completion(.denied(.targetUnavailable)); return .unavailable
        }
        let request = DocumentLifecycleRequest(id: UUID(), windowID: windowID, sessionID: ObjectIdentifier(session),
                                               documentID: session.documentID, revision: session.revision,
                                               intent: intent, phase: .evaluating)
        let entry = Entry(session: session, request: request, completion: completion)
        entries[windowID] = entry
        let blocked = isBlocked(session)
        guard entries[windowID] === entry else { return .started(request.id) }
        if let reason = invalidation(for: entry) { finish(entry, .invalidated(reason)) }
        else if blocked { finish(entry, .denied(.conflictingFileOperation)) }
        else if !session.isDirty { authorize(entry, reason: .clean) }
        else {
            entry.request.phase = .awaitingDecision
            prompt.present(entry.request) { [weak self] decision in
                self?.decide(decision, windowID: windowID, requestID: request.id)
            }
        }
        return .started(request.id)
    }

    @discardableResult func cancel(windowID: UUID) -> Bool {
        guard let entry = entries[windowID] else { return false }
        finish(entry, .cancelled)
        return true
    }

    @discardableResult func cancel(windowID: UUID, requestID: UUID) -> Bool {
        guard entries[windowID]?.request.id == requestID else { return false }
        return cancel(windowID: windowID)
    }

    /// Consume a complete exit batch without performing any per-window leave.
    /// All injected checks run BEFORE the final, side-effect-free revision pass.
    /// A failed batch consumes nothing; the caller cancels its exact requests.
    func consumeApplicationExit(_ grants: [DocumentLeaveAuthorization], finalCheck: () -> Bool = { true }) -> Bool {
        guard Set(grants.map { $0.request.windowID }).count == grants.count else { return false }
        var checked: [(DocumentLeaveAuthorization, Entry, DocumentSession)] = []
        for grant in grants {
            guard grant.request.intent == .applicationExit,
                  let entry = entries[grant.request.windowID], entry.authorization == grant,
                  let session = entry.session, invalidation(for: entry) == nil,
                  !isBlocked(session) else { return false }
            checked.append((grant, entry, session))
        }
        guard finalCheck() else { return false }
        for (grant, entry, session) in checked {
            guard entries[grant.request.windowID] === entry, entry.authorization == grant,
                  ObjectIdentifier(session) == grant.request.sessionID,
                  session.documentID == grant.request.documentID, session.revision == grant.request.revision,
                  grant.reason == .discarded || !session.isDirty else { return false }
        }
        for (grant, _, _) in checked { entries.removeValue(forKey: grant.request.windowID) }
        return true
    }

    /// Check and synchronously hand off on MainActor, with no suspension point.
    /// Copies of a consumed/stale capability cannot authorize another operation.
    @discardableResult func consume(_ authorization: DocumentLeaveAuthorization) -> Bool {
        guard let entry = entries[authorization.request.windowID], entry.authorization == authorization else { return false }
        guard let session = entry.session else {
            entries.removeValue(forKey: entry.request.windowID); return false
        }
        // Injected checks may reenter, edit or start a new request. Validate AFTER
        // them and never remove a replacement entry created by that reentrancy.
        let blocked = isBlocked(session)
        let failure = invalidation(for: entry)
        guard entries[entry.request.windowID] === entry else { return false }
        guard failure == nil, !blocked,
              authorization.reason == .discarded || !session.isDirty else {
            entries.removeValue(forKey: entry.request.windowID)
            return false
        }
        entries.removeValue(forKey: entry.request.windowID)
        executor.performLeave(entry.request)
        return true
    }

    private func decide(_ decision: DocumentLifecycleDecision, windowID: UUID, requestID: UUID) {
        guard let entry = entries[windowID], entry.request.id == requestID,
              entry.request.phase == .awaitingDecision else { return }
        if case .cancel = decision { finish(entry, .cancelled); return }
        if let reason = invalidation(for: entry) { finish(entry, .invalidated(reason)); return }
        guard let session = entry.session else { finish(entry, .invalidated(.targetUnavailable)); return }
        guard !isBlocked(session) else { finish(entry, .denied(.conflictingFileOperation)); return }
        guard entries[windowID] === entry else { return }
        // Dismissal can synchronously invoke old prompt callbacks. Change phase first.
        entry.request.phase = .evaluating
        prompt.dismiss(requestID: requestID)
        guard entries[windowID] === entry else { return }
        // The prompt adapter itself may reenter and edit/replace the document.
        if let reason = invalidation(for: entry) { finish(entry, .invalidated(reason)); return }
        switch decision {
        case .discard: authorize(entry, reason: .discarded)
        case .save:
            entry.request.phase = .saving
            saver.save(session: session, request: entry.request, isCurrent: { [weak self] in
                guard let self, self.entries[windowID] === entry, entry.request.phase == .saving else { return false }
                return self.invalidation(for: entry) == nil
            }) { [weak self] outcome in
                self?.saved(outcome, windowID: windowID, requestID: requestID)
            }
        case .cancel: break
        }
    }

    private func saved(_ outcome: DocumentLifecycleSaveOutcome, windowID: UUID, requestID: UUID) {
        guard let entry = entries[windowID], entry.request.id == requestID, entry.request.phase == .saving else { return }
        if let reason = invalidation(for: entry) { finish(entry, .invalidatedDuringSave(reason, outcome: outcome)); return }
        guard let session = entry.session else { finish(entry, .invalidated(.targetUnavailable)); return }
        switch outcome {
        case .cancelled: finish(entry, .cancelled)
        case .invalidated: finish(entry, .denied(.unconfirmedSave))
        case .failed(let error): finish(entry, .saveFailed(error))
        case .saved(let result):
            guard result.receipt.documentID == entry.request.documentID,
                  result.receipt.revision == entry.request.revision,
                  session.lastConfirmedSave == result.receipt,
                  result.confirmation != .differentDocument, result.confirmation != .superseded else {
                finish(entry, .denied(.unconfirmedSave)); return
            }
            guard !session.isDirty else { finish(entry, .denied(.notClean)); return }
            authorize(entry, reason: .saved)
        }
    }

    private func authorize(_ entry: Entry, reason: DocumentLeaveAuthorization.Reason) {
        guard entries[entry.request.windowID] === entry else { return }
        guard let session = entry.session else { finish(entry, .invalidated(.targetUnavailable)); return }
        let blocked = isBlocked(session)
        let failure = invalidation(for: entry)
        guard entries[entry.request.windowID] === entry else { return }
        if let failure { finish(entry, .invalidated(failure)); return }
        guard !blocked else { finish(entry, .denied(.conflictingFileOperation)); return }
        guard reason == .discarded || !session.isDirty else { finish(entry, .denied(.notClean)); return }
        entry.request.phase = .authorized
        let authorization = DocumentLeaveAuthorization(request: entry.request, reason: reason)
        entry.authorization = authorization
        let completions = entry.completions
        entry.completions.removeAll()
        for completion in completions { completion(.authorized(authorization)) }
    }

    private func invalidation(for entry: Entry) -> DocumentLifecycleInvalidation? {
        guard let session = entry.session, let current = executor.session(for: entry.request.windowID) else { return .targetUnavailable }
        guard current === session, ObjectIdentifier(session) == entry.request.sessionID else { return .sessionChanged }
        guard session.documentID == entry.request.documentID else { return .documentReplaced }
        guard session.revision == entry.request.revision else { return .revisionChanged }
        return nil
    }
    private func isBlocked(_ session: DocumentSession) -> Bool {
        session.saveService.hasPendingRequests || hasConflictingOperation(session)
    }
    private func finish(_ entry: Entry, _ result: DocumentLifecycleResult) {
        guard entries[entry.request.windowID] === entry else { return }
        entries.removeValue(forKey: entry.request.windowID)
        let completions = entry.completions
        entry.completions.removeAll()
        if entry.request.phase == .awaitingDecision { prompt.dismiss(requestID: entry.request.id) }
        for completion in completions { completion(result) }
    }
}
