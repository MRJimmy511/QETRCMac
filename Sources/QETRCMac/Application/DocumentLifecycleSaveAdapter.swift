import Foundation

/// Uses the existing full-document service. Destination UI is injected, not AppKit.
@MainActor final class DocumentLifecycleSaveAdapter: DocumentLifecycleSaving {
    typealias DestinationPicker = @MainActor (DocumentLifecycleRequest, String,
                                               @escaping @MainActor (URL?) -> Void) -> Void
    private let chooseDestination: DestinationPicker

    init(chooseDestination: @escaping DestinationPicker) { self.chooseDestination = chooseDestination }

    func save(session: DocumentSession, request: DocumentLifecycleRequest,
              isCurrent: @escaping @MainActor () -> Bool,
              completion: @escaping @MainActor (DocumentLifecycleSaveOutcome) -> Void) {
        var selected = false
        let select: @MainActor (URL?) -> Void = { [weak session] url in
            guard !selected else { return }
            selected = true
            guard let session, isCurrent(), ObjectIdentifier(session) == request.sessionID,
                  session.documentID == request.documentID, session.revision == request.revision else {
                completion(.invalidated); return
            }
            guard let url else { completion(.cancelled); return }
            session.saveService.save(to: url) { [weak session] result in
                guard let session else { completion(.invalidated); return }
                // A write callback runs inside drain; later queued writes must
                // finish before lifecycle code can evaluate or consume a grant.
                session.saveService.whenIdle {
                    switch result {
                    case .success(let result): completion(.saved(result))
                    case .failure(let error): completion(.failed(error))
                    }
                }
            }
        }
        if let url = session.sourceURL, ["pyetgr", "json"].contains(url.pathExtension.lowercased()),
           (try? session.isProtectedImportSource(url)) == false {
            select(url)
        } else {
            chooseDestination(request, "\(session.document.title).pyetgr", select)
        }
    }
}
