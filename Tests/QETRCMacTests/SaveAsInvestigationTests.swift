import Foundation
import Testing
@testable import QETRCMac

@MainActor private func saveAsInvestigationDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e6i-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

// Session provenance is NOT the current active file claim. Same document titles
// after Save As must never be used as a file-identity assertion.
@Test(arguments: [false, true]) @MainActor
func investigationSaveAsSeparatesActiveClaimFromImportProvenance(_ protected: Bool) throws {
    try saveAsInvestigationDirectory { dir in
        let original = dir.appendingPathComponent("A.pyetgr"), copy = dir.appendingPathComponent("C.pyetgr")
        var root = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(.preview)) as? [String: Any])
        if protected {
            var trains = try #require(root["trains"] as? [[String: Any]])
            trains.append(["timetable": []]); root["trains"] = trains
        }
        let bytes = try JSONSerialization.data(withJSONObject: root)
        try bytes.write(to: original)
        let a = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, done in done(copy) })
        a.open(original); a.addTrain()
        let owner = a.session, documentID = owner.documentID, registry = owner.fileRegistry, windowID = UUID()
        var activated = 0
        registry.attachWindow(session: owner, windowID: windowID) { activated += 1 }
        defer { registry.windowClosed(sessionID: owner.registryID, windowID: windowID) }
        let provenance = owner.importMetadata
        a.saveAs()
        #expect(a.session === owner && owner.documentID == documentID && a.sourceURL == copy && !a.isDirty)
        #expect(owner.importMetadata == provenance && owner.importSafetyPolicy == (protected ? .requiresSaveAs : .allowsOriginalOverwrite))
        #expect(try owner.importMetadata?.source.matches(original) == true)
        #expect(try registry.existingOwner(of: original) == nil)
        #expect(try registry.existingOwner(of: copy) == owner.registryID)
        #expect(try owner.isProtectedImportSource(original) == protected)
        #expect(try Data(contentsOf: original) == bytes)
        if protected {
            #expect(throws: ImportSafetyError.self) { try a.writeExport(Data("not a document".utf8), to: original) }
        }
        let router = ApplicationFileOpenRouter(registry: registry)
        var created = 0
        router.createWindow = { created += 1 }
        #expect(router.open(original) && created == 1)
        let requestID = try #require(router.pendingRequestIDs.first)
        router.cancelIncoming(requestID)
        let b = DiagramWorkspace(document: .preview); b.open(original)
        #expect(a.document.title == b.document.title && a.session.registryID != b.session.registryID)
        #expect(a.sourceURL == copy && b.sourceURL == original)
        let originalIdentity = try FileIdentity(original), copyIdentity = try FileIdentity(copy)
        #expect(originalIdentity.compare(to: copyIdentity) == .different)
        #expect(router.open(copy) && created == 1 && activated == 1)
        let symbol = dir.appendingPathComponent("symbol.pyetgr"), hard = dir.appendingPathComponent("hard.pyetgr")
        try FileManager.default.createSymbolicLink(at: symbol, withDestinationURL: copy)
        try FileManager.default.linkItem(at: copy, to: hard)
        #expect(router.open(symbol) && router.open(hard) && activated == 3 && created == 1)
        a.addTrain(); a.save()
        #expect(!a.isDirty && a.sourceURL == copy)
        #expect(try registry.existingOwner(of: copy) == owner.registryID)
        #expect(try registry.existingOwner(of: symbol) == owner.registryID)
        #expect(!registry.hasPendingFileOperations)
    }
}

@Test(arguments: ["cancel", "occupied", "write"]) @MainActor
func investigationCancelledOrFailedSaveAsPreservesOriginalRegistration(_ mode: String) throws {
    try saveAsInvestigationDirectory { dir in
        struct WriteFailure: Error {}
        let original = dir.appendingPathComponent("A.pyetgr"), occupied = dir.appendingPathComponent("B.pyetgr")
        let destination = dir.appendingPathComponent("C.pyetgr"), bytes = try QETRCFileEncoder.encode(.preview)
        try bytes.write(to: original); try bytes.write(to: occupied)
        let b = DiagramWorkspace(document: .preview); b.open(occupied)
        let a = DiagramWorkspace(document: .preview, saveDependencies: .init(writeAtomically: { data, url in
            if mode == "write" { throw WriteFailure() }
            try data.write(to: url, options: .atomic)
        }), saveDestinationPicker: { _, done in done(mode == "cancel" ? nil : (mode == "occupied" ? occupied : destination)) })
        a.open(original); a.addTrain(); a.undo()
        let revision = a.session.revision, checkpoint = a.session.savedStateID, identity = a.session.documentID
        #expect(a.session.canRedo)
        a.saveAs()
        #expect(a.sourceURL == original && a.session.documentID == identity)
        #expect(a.session.revision == revision && a.session.savedStateID == checkpoint && a.session.canRedo)
        #expect(a.session.lastConfirmedSave == nil)
        #expect(try a.session.fileRegistry.existingOwner(of: original) == a.session.registryID)
        #expect(try a.session.fileRegistry.existingOwner(of: occupied) == b.session.registryID)
        #expect(!a.session.fileRegistry.hasPendingFileOperations)
        #expect(try Data(contentsOf: original) == bytes && Data(contentsOf: occupied) == bytes)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }
}

@Test @MainActor func investigationLiteralColonDestinationIsDistinctFromIntendedPath() throws {
    try saveAsInvestigationDirectory { dir in
        let original = dir.appendingPathComponent("A.pyetgr"), intended = dir.appendingPathComponent("B.pyetgr")
        let literal = dir.appendingPathComponent(":private:tmp:investigation:B.pyetgr")
        let bytes = try QETRCFileEncoder.encode(.preview)
        try bytes.write(to: original); try bytes.write(to: intended)
        let a = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, done in done(literal) })
        let b = DiagramWorkspace(document: .preview); b.open(intended)
        a.open(original); a.addTrain(); a.saveAs()
        #expect(a.sourceURL == literal && !a.isDirty)
        #expect(try a.session.fileRegistry.existingOwner(of: original) == nil)
        #expect(try a.session.fileRegistry.existingOwner(of: literal) == a.session.registryID)
        #expect(try a.session.fileRegistry.existingOwner(of: intended) == b.session.registryID)
        #expect(try FileIdentity(literal).compare(to: FileIdentity(intended)) == .different)
        #expect(try Data(contentsOf: original) == bytes && Data(contentsOf: intended) == bytes)
        a.addTrain(); a.save()
        #expect(!a.isDirty && a.sourceURL == literal)
        #expect(!a.session.fileRegistry.hasPendingFileOperations)
    }
}
