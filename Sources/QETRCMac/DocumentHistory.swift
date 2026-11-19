import Foundation
import Observation

/// Bounded snapshot history. Diagram documents intentionally preserve unknown JSON
/// payloads, so snapshots are safer than trying to derive inverse edits for every
/// cross-linked operation.
@Observable final class DocumentHistory {
    struct Snapshot {
        let document: DiagramDocument
        let stateID: DocumentStateID
    }
    private struct Entry {
        let snapshot: Snapshot
        let actionName: String?
    }
    private var undoStack: [Entry] = []
    private var redoStack: [Entry] = []
    private let limit: Int

    init(limit: Int = 100) { self.limit = limit }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoActionName: String? { undoStack.last?.actionName }

    func record(_ snapshot: Snapshot, actionName: String? = nil) {
        undoStack.append(Entry(snapshot: snapshot, actionName: actionName))
        if undoStack.count > limit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo(current: Snapshot) -> Snapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(Entry(snapshot: current, actionName: previous.actionName))
        return previous.snapshot
    }

    func redo(current: Snapshot) -> Snapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(Entry(snapshot: current, actionName: next.actionName))
        return next.snapshot
    }

    // Value-only adapters retain the existing isolated history API and tests.
    // Session always uses identified snapshots; these share the same two stacks.
    func record(_ document: DiagramDocument) {
        record(Snapshot(document: document, stateID: DocumentStateID()))
    }
    func undo(current: DiagramDocument) -> DiagramDocument? {
        undo(current: Snapshot(document: current, stateID: DocumentStateID()))?.document
    }
    func redo(current: DiagramDocument) -> DiagramDocument? {
        redo(current: Snapshot(document: current, stateID: DocumentStateID()))?.document
    }
    func invalidateRedo() { redoStack.removeAll() }
    func clear() { undoStack.removeAll(); redoStack.removeAll() }
}
