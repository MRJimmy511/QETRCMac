import Foundation
import Testing
@testable import QETRCMac

@MainActor private func externalEvidenceDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e6-external-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@Test(arguments: ["content", "same-bytes-replacement", "mtime-only"]) @MainActor
func externalEvidenceChangedActiveFileIsRefusedWithoutLosingEdits(_ change: String) throws {
    try externalEvidenceDirectory { dir in
        let url = dir.appendingPathComponent("A.pyetgr"), bytes = try QETRCFileEncoder.encode(.preview)
        try bytes.write(to: url)
        let registry = OpenDocumentRegistry()
        var writes = 0
        let session = DocumentSession(document: .preview, saveDependencies: .init(writeAtomically: { _, _ in writes += 1 }),
                                      fileRegistry: registry)
        session.sourceURL = url
        session.document.note = "unsaved local edit"
        let revision = session.revision, checkpoint = session.savedStateID
        let expected = try FileDiskVersion.read(FileIdentity(url))
        switch change {
        case "content":
            try Data("external content".utf8).write(to: url)
        case "same-bytes-replacement":
            let other = dir.appendingPathComponent("replacement.pyetgr")
            try bytes.write(to: other)
            // Both files exist first, so distinct live resources are guaranteed.
            #expect(try FileIdentity(other).resource != FileIdentity(url).resource)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: other)
        default:
            let modified = try #require(expected?.modified)
            try FileManager.default.setAttributes([.modificationDate: modified.addingTimeInterval(60)], ofItemAtPath: url.path)
        }
        let actual = try FileDiskVersion.read(FileIdentity(url)), external = try Data(contentsOf: url)
        #expect(expected != actual)
        if change != "content" { #expect(expected?.digest == actual?.digest) }
        var failure: Error?
        session.saveService.save(to: url) { if case .failure(let error) = $0 { failure = error } }
        #expect(failure as? OpenDocumentRegistry.RegistryError == .externalChange)
        #expect(writes == 0 && session.revision == revision && session.savedStateID == checkpoint && session.isDirty)
        #expect(session.document.note == "unsaved local edit" && session.sourceURL == url)
        #expect(try Data(contentsOf: url) == external)
        #expect(!registry.hasPendingFileOperations)
    }
}

@Test @MainActor func externalEvidenceUnownedTargetChangedAfterReservationIsRefused() throws {
    try externalEvidenceDirectory { dir in
        let source = dir.appendingPathComponent("source.pyetgr"), target = dir.appendingPathComponent("target.pyetgr")
        let bytes = try QETRCFileEncoder.encode(.preview), external = Data("external target change".utf8)
        try bytes.write(to: source); try bytes.write(to: target)
        let registry = OpenDocumentRegistry()
        var writes = 0
        let session = DocumentSession(document: .preview, saveDependencies: .init(encode: { document in
            // Exact preparation boundary: reserve has completed, final validate has not.
            try external.write(to: target)
            return try QETRCFileEncoder.encode(document)
        }, writeAtomically: { _, _ in writes += 1 }), fileRegistry: registry)
        session.sourceURL = source; session.document.note = "local"
        let revision = session.revision, checkpoint = session.savedStateID
        var failure: Error?
        session.saveService.save(to: target) { if case .failure(let error) = $0 { failure = error } }
        #expect(failure as? OpenDocumentRegistry.RegistryError == .externalChange)
        #expect(writes == 0 && session.sourceURL == source && session.isDirty)
        #expect(session.revision == revision && session.savedStateID == checkpoint)
        #expect(try Data(contentsOf: target) == external && Data(contentsOf: source) == bytes)
        #expect(!registry.hasPendingFileOperations)
    }
}

@Test(arguments: ["ordinary.pyetgr", ":private:tmp:literal.pyetgr"]) @MainActor
func externalEvidenceNoExternalChangeAllowsBoundedRepeatedAtomicSaves(_ name: String) throws {
    try externalEvidenceDirectory { dir in
        let original = dir.appendingPathComponent("A.pyetgr"), target = dir.appendingPathComponent(name)
        let bytes = try QETRCFileEncoder.encode(.preview)
        try bytes.write(to: original)
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, done in done(target) })
        workspace.open(original); workspace.addTrain(); workspace.saveAs()
        #expect(workspace.sourceURL == target && !workspace.isDirty)
        for index in 0..<3 {
            workspace.document.note = "bounded save \(index)"
            let revision = workspace.session.revision
            workspace.save()
            #expect(!workspace.isDirty && workspace.session.revision == revision)
            #expect(workspace.session.lastConfirmedSave?.revision == revision)
            #expect(try DocumentLoadService.load(from: target).document.note == "bounded save \(index)")
            #expect(try workspace.session.fileRegistry.existingOwner(of: target) == workspace.session.registryID)
            #expect(try workspace.session.fileRegistry.existingOwner(of: original) == nil)
        }
        #expect(try Data(contentsOf: original) == bytes)
        #expect(!workspace.session.fileRegistry.hasPendingFileOperations)
    }
}
