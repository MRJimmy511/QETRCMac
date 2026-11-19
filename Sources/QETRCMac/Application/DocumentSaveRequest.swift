import Foundation

/// Immutable encoded content, never a second mutable document store.
struct DocumentSaveRequest {
    let id: UUID
    let sequence: UInt64
    let documentID: UUID
    let revision: DocumentRevision
    let targetURL: URL
    let data: Data
}

/// A fact about a completed disk write, distinct from the current document.
struct DocumentSaveReceipt: Equatable {
    let requestID: UUID
    let sequence: UInt64
    let documentID: UUID
    let revision: DocumentRevision
    let targetURL: URL
    let byteCount: Int

    init(_ request: DocumentSaveRequest) {
        requestID = request.id
        sequence = request.sequence
        documentID = request.documentID
        revision = request.revision
        targetURL = request.targetURL
        byteCount = request.data.count
    }
}

enum DocumentSaveConfirmation: Equatable {
    case currentRevision
    /// Generation changed. This is NOT acceptance of the old revision as current.
    case interveningChanges(contentMatches: Bool)
    case differentDocument
    case superseded
}

struct DocumentSaveResult {
    let receipt: DocumentSaveReceipt
    let confirmation: DocumentSaveConfirmation
}
