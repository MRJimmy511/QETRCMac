import Foundation

/// One service per Session. Synchronous MainActor FIFO, including reentrant saves.
/// No background/async I/O, file coordination or cross-session file locking.
@MainActor final class DocumentSaveService {
    struct Dependencies {
        var encode: @MainActor (DiagramDocument) throws -> Data = { try QETRCFileEncoder.encode($0) }
        var writeAtomically: @MainActor (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    }

    enum SaveError: LocalizedError {
        case invalidFullDocumentTarget
        case documentReplacedBeforeWrite
        var errorDescription: String? {
            switch self {
            case .invalidFullDocumentTarget: "完整运行图只能保存到本地 .pyetgr 或 .json 文件。"
            case .documentReplacedBeforeWrite: "文档已被替换，尚未开始的旧保存请求已取消。"
            }
        }
    }

    typealias Completion = @MainActor (Result<DocumentSaveResult, Error>) -> Void

    @MainActor private final class Pending {
        let id = UUID()
        let sequence: UInt64
        let documentID: UUID
        let revision: DocumentRevision
        let targetURL: URL
        let completion: Completion
        var prepared: Result<DocumentSaveRequest, Error>?
        var permit: OpenDocumentRegistry.Permit?

        init(sequence: UInt64, documentID: UUID, revision: DocumentRevision, targetURL: URL,
             completion: @escaping Completion) {
            self.sequence = sequence; self.documentID = documentID
            self.revision = revision; self.targetURL = targetURL; self.completion = completion
        }
    }

    private unowned let session: DocumentSession
    private let dependencies: Dependencies
    private var sequence: UInt64 = 0
    private var pending: [Pending] = []
    private var isWriting = false
    private var idleCallbacks: [@MainActor () -> Void] = []
    private(set) var lastDiskWrite: DocumentSaveReceipt?

    /// Includes preparation, queued writes and completion delivery inside drain.
    var hasPendingRequests: Bool { isWriting || !pending.isEmpty }

    /// Observation-only lifecycle adapter: existing save completion order is unchanged.
    func whenIdle(_ callback: @escaping @MainActor () -> Void) {
        if hasPendingRequests { idleCallbacks.append(callback) }
        else { callback() }
    }

    private func notifyIdle() {
        guard !hasPendingRequests else { return }
        let callbacks = idleCallbacks
        idleCallbacks.removeAll()
        for callback in callbacks {
            if hasPendingRequests { idleCallbacks.append(callback) }
            else { callback() }
        }
    }

    init(session: DocumentSession, dependencies: Dependencies) {
        self.session = session
        self.dependencies = dependencies
    }

    /// The ordinary caller completes synchronously. A reentrant caller queues and
    /// receives its completion after the active request, before the outer drain ends.
    @discardableResult
    func save(to targetURL: URL, completion: @escaping Completion = { _ in }) -> UUID {
        sequence += 1
        let job = Pending(sequence: sequence, documentID: session.documentID, revision: session.revision,
                          targetURL: targetURL, completion: completion)
        // Reserve FIFO position BEFORE invoking an encoder that could reenter us.
        pending.append(job)
        let snapshot = session.document
        job.prepared = Result {
            guard targetURL.isFileURL, ["pyetgr", "json"].contains(targetURL.pathExtension.lowercased()) else {
                throw SaveError.invalidFullDocumentTarget
            }
            try session.validateWriteTarget(targetURL)
            job.permit = try session.fileRegistry.reserve(targetURL, session: session, operation: .save, requestID: job.id)
            let data = try dependencies.encode(snapshot)
            return DocumentSaveRequest(id: job.id, sequence: job.sequence, documentID: job.documentID,
                                       revision: job.revision, targetURL: job.targetURL, data: data)
        }
        drain()
        return job.id
    }

    private func drain() {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false; notifyIdle() }
        // An unfinished head preparation blocks later requests, not just writes.
        while let job = pending.first, let prepared = job.prepared {
            pending.removeFirst()
            // Retain through encoding, queue wait, disk I/O and completion.
            // Exact-token release cannot remove a newer reentrant reservation.
            defer { if let permit = job.permit { session.fileRegistry.release(permit) } }
            let result = Result<DocumentSaveResult, Error> {
                let request = try prepared.get()
                guard request.documentID == session.documentID else { throw SaveError.documentReplacedBeforeWrite }
                let scoped = request.targetURL.startAccessingSecurityScopedResource()
                defer { if scoped { request.targetURL.stopAccessingSecurityScopedResource() } }
                try session.validateWriteTarget(request.targetURL)
                guard let permit = job.permit else { throw OpenDocumentRegistry.RegistryError.stale }
                try session.fileRegistry.validate(permit, session: session)
                try dependencies.writeAtomically(request.data, request.targetURL)
                let receipt = DocumentSaveReceipt(request)
                lastDiskWrite = receipt
                let confirmation = session.confirmDiskWrite(receipt)
                session.fileRegistry.didWrite(permit, session: session)
                return DocumentSaveResult(receipt: receipt, confirmation: confirmation)
            }
            job.completion(result)
        }
    }
}
