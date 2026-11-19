import Observation
import Foundation

/// Owns the authoritative, in-memory document for one workspace.
///
/// DiagramDocument remains a value type. Copies used for history, encoding or
/// calculations are snapshots, not independently synchronized document stores.
/// Session owns the one snapshot history and its full-document save coordinator.
@MainActor @Observable
final class DocumentSession {
    private var storedDocument: DiagramDocument
    private let history: DocumentHistory
    @ObservationIgnored private var isPerformingTransaction = false
    /// Derived topology only: never contains an authoritative document snapshot.
    @ObservationIgnored private var cachedBinding: (UUID, DocumentRevision, DocumentBindingResult)?
    var bindingResult: DocumentBindingResult {
        let revision = revision
        if let cachedBinding, cachedBinding.0 == documentID, cachedBinding.1 == revision { return cachedBinding.2 }
        let result = TrainRailwayBinding.bind(document: storedDocument)
        cachedBinding = (documentID, revision, result)
        return result
    }
    private(set) var currentStateID: DocumentStateID
    private(set) var savedStateID: DocumentStateID
    private(set) var generation: UInt64 = 0
    /// Changes on open/new, not on edit or undo. Prevents old saves attaching to a
    /// different document even though the window/Session object is the same.
    private(set) var documentID = UUID()
    let registryID = UUID()
    let fileRegistry: OpenDocumentRegistry
    var sourceURL: URL? { didSet { fileRegistry.sourceChanged(self) } }
    private(set) var importMetadata: DocumentImportMetadata?
    var importDiagnostics: [ImportDiagnostic] { importMetadata?.diagnostics ?? [] }
    var importSafetyPolicy: ImportSafetyPolicy { importMetadata?.policy ?? .allowsOriginalOverwrite }

    func isProtectedImportSource(_ url: URL) throws -> Bool {
        guard let importMetadata, importMetadata.policy == .requiresSaveAs else { return false }
        return try importMetadata.source.matches(url)
    }

    func validateWriteTarget(_ url: URL) throws {
        if try isProtectedImportSource(url) { throw ImportSafetyError.protectedOriginal(importMetadata!.source.url) }
    }
    private(set) var lastConfirmedSave: DocumentSaveReceipt?
    private let saveDependencies: DocumentSaveService.Dependencies
    @ObservationIgnored private(set) lazy var saveService = DocumentSaveService(session: self, dependencies: saveDependencies)

    /// Legacy/Binding escape hatch, NOT a transaction. A borrowed write is
    /// conservatively treated as a change, even if a caller writes equal values.
    /// It invalidates redo and dirty identity but cannot invent an undo snapshot.
    var document: DiagramDocument {
        get { storedDocument }
        set { storedDocument = newValue; noteUntrackedWrite() }
        _modify {
            defer { noteUntrackedWrite() }
            yield &storedDocument
        }
    }

    var revision: DocumentRevision { .init(stateID: currentStateID, generation: generation) }
    var isDirty: Bool { currentStateID != savedStateID }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    var undoActionName: String? { history.undoActionName }

    init(document: DiagramDocument, historyLimit: Int = 100,
         saveDependencies: DocumentSaveService.Dependencies = .init(),
         fileRegistry: OpenDocumentRegistry = .shared) {
        var resolved = document
        resolved.resolvePathReferences()
        storedDocument = resolved
        self.fileRegistry = fileRegistry
        self.saveDependencies = saveDependencies
        history = DocumentHistory(limit: historyLimit)
        let initial = DocumentStateID()
        currentStateID = initial
        savedStateID = initial
        fileRegistry.register(self)
    }

    /// Edits a disposable value snapshot. Only an explicit changed result commits.
    /// Throws/no-op leave the document, history, identity and generation untouched.
    @discardableResult
    func performTransaction(_ transaction: DocumentTransaction,
                            _ edit: (inout DiagramDocument) throws -> DocumentTransaction.Change) rethrows -> Bool {
        guard !isPerformingTransaction else { return false }
        isPerformingTransaction = true
        defer { isPerformingTransaction = false }
        let before = legacySnapshot()
        let startingGeneration = generation
        var candidate = storedDocument
        guard try edit(&candidate) == .changed else { return false }
        // A legacy write or lifecycle call inside a closure must not be
        // overwritten by a candidate based on an obsolete document revision.
        guard generation == startingGeneration else { return false }
        history.record(before, actionName: transaction.name)
        storedDocument = candidate
        currentStateID = DocumentStateID()
        generation += 1
        return true
    }

    @discardableResult func undo() -> Bool {
        guard !isPerformingTransaction, let restored = history.undo(current: legacySnapshot()) else { return false }
        restore(restored)
        return true
    }

    @discardableResult func redo() -> Bool {
        guard !isPerformingTransaction, let restored = history.redo(current: legacySnapshot()) else { return false }
        restore(restored)
        return true
    }

    func replaceDocument(_ document: DiagramDocument, importMetadata: DocumentImportMetadata? = nil) {
        var resolved = document
        resolved.resolvePathReferences()
        storedDocument = resolved
        currentStateID = DocumentStateID()
        savedStateID = currentStateID
        generation += 1
        documentID = UUID()
        sourceURL = nil
        lastConfirmedSave = nil
        self.importMetadata = importMetadata
        history.clear()
    }

    @discardableResult func markSaved(ifCurrent checkpoint: DocumentRevision) -> Bool {
        guard checkpoint == revision else { return false }
        savedStateID = checkpoint.stateID
        return true
    }

    /// Called only AFTER this Session's serial service successfully writes bytes.
    /// Keep markSaved(ifCurrent:) strict: an old generation never claims to be the
    /// current revision. Nevertheless, the real disk checkpoint must record the
    /// written state; dirty is then compared with that state, not an obsolete file.
    func confirmDiskWrite(_ receipt: DocumentSaveReceipt) -> DocumentSaveConfirmation {
        guard receipt.documentID == documentID else { return .differentDocument }
        guard receipt.sequence > (lastConfirmedSave?.sequence ?? 0),
              receipt.revision.generation <= generation else { return .superseded }
        let exactRevision = receipt.revision == revision
        let contentMatches = receipt.revision.stateID == currentStateID
        if exactRevision { markSaved(ifCurrent: receipt.revision) }
        else { savedStateID = receipt.revision.stateID }
        lastConfirmedSave = receipt
        sourceURL = receipt.targetURL
        return exactRevision ? .currentRevision : .interveningChanges(contentMatches: contentMatches)
    }

    // Compatibility bridges for commands not migrated to atomic transactions.
    // A capture can still create an invalid entry if the legacy command is a no-op.
    func legacySnapshot() -> DocumentHistory.Snapshot {
        .init(document: storedDocument, stateID: currentStateID)
    }
    func recordLegacySnapshot(_ snapshot: DocumentHistory.Snapshot) { history.record(snapshot) }
    func captureLegacyUndo() { recordLegacySnapshot(legacySnapshot()) }
    func markLegacyDirty() { if !isDirty { noteUntrackedWrite() } }

    private func noteUntrackedWrite() {
        currentStateID = DocumentStateID()
        generation += 1
        history.invalidateRedo()
    }

    private func restore(_ snapshot: DocumentHistory.Snapshot) {
        storedDocument = snapshot.document
        currentStateID = snapshot.stateID
        generation += 1
    }
}
