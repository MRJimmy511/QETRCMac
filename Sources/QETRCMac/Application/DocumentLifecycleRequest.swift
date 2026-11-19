import Foundation

enum DocumentLifecycleIntent: Equatable {
    case closeWindow
    case replaceDocument(URL)
    /// Permission for this window's document only; not an application exit queue.
    case applicationExit
}

struct DocumentLifecycleRequest: Equatable {
    enum Phase: Equatable { case evaluating, awaitingDecision, saving, authorized }
    let id: UUID
    let windowID: UUID
    let sessionID: ObjectIdentifier
    let documentID: UUID
    let revision: DocumentRevision
    let intent: DocumentLifecycleIntent
    var phase: Phase
}

struct DocumentLeaveAuthorization: Equatable {
    enum Reason: Equatable { case clean, saved, discarded }
    // A newly constructed lookalike cannot match the stored capability.
    let id = UUID()
    let request: DocumentLifecycleRequest
    let reason: Reason
}

enum DocumentLifecycleDecision { case save, discard, cancel }
enum DocumentLifecycleSubmission: Equatable {
    case started(UUID), joined(UUID)
    case conflict(activeRequestID: UUID)
    case unavailable
}
enum DocumentLifecycleInvalidation: Equatable {
    case targetUnavailable, sessionChanged, documentReplaced, revisionChanged
}
enum DocumentLifecycleDenial: Equatable {
    case targetUnavailable, conflictingFileOperation, unconfirmedSave, notClean
    case conflictingIntent(activeRequestID: UUID)
}
enum DocumentLifecycleResult {
    case authorized(DocumentLeaveAuthorization)
    case cancelled
    case denied(DocumentLifecycleDenial)
    case invalidated(DocumentLifecycleInvalidation)
    /// Keep the disk/save fact even though this request can no longer authorize leaving.
    case invalidatedDuringSave(DocumentLifecycleInvalidation, outcome: DocumentLifecycleSaveOutcome)
    case saveFailed(any Error)
}
enum DocumentLifecycleSaveOutcome {
    case saved(DocumentSaveResult)
    case cancelled, invalidated
    case failed(any Error)
}

@MainActor protocol DocumentLifecyclePrompting {
    func present(_ request: DocumentLifecycleRequest,
                 completion: @escaping @MainActor (DocumentLifecycleDecision) -> Void)
    func dismiss(requestID: UUID)
}

@MainActor protocol DocumentLifecycleExecuting {
    /// Borrow the current window's Session, not a cached document snapshot.
    func session(for windowID: UUID) -> DocumentSession?
    /// Synchronous handoff after capability consumption. E1 installs no real UI executor.
    func performLeave(_ request: DocumentLifecycleRequest)
}

@MainActor protocol DocumentLifecycleSaving {
    func save(session: DocumentSession, request: DocumentLifecycleRequest,
              isCurrent: @escaping @MainActor () -> Bool,
              completion: @escaping @MainActor (DocumentLifecycleSaveOutcome) -> Void)
}
