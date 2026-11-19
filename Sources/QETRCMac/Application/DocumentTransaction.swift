import Foundation

/// A document state's identity survives undo/redo; it is not a revision counter.
struct DocumentStateID: Hashable, Sendable {
    private let value = UUID()
}

/// Generation distinguishes visits to the same state, including undo/redo.
struct DocumentRevision: Equatable, Sendable {
    let stateID: DocumentStateID
    let generation: UInt64
}

struct DocumentTransaction {
    let name: String
    init(_ name: String) { self.name = name }

    /// Callers compare the fields they own, never the entire document's JSON.
    enum Change { case changed, unchanged }
}
