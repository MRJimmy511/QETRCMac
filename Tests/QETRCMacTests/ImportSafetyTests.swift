import Foundation
import Testing
@testable import QETRCMac

private func importFixture(_ name: String) throws -> [[String: Any]] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("Fixtures/Compatibility/E2/\(name).json")
    return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
}
@MainActor private func withImportDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-e2-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}
private func diagnosticJSON(_ name: String) throws -> Data {
    let fixture = try #require(importFixture("diagnostics").first { $0["name"] as? String == name })
    return try JSONSerialization.data(withJSONObject: #require(fixture["document"]))
}

@Test @MainActor func importSafetyLossyOpenDirectSaveCannotOverwriteOriginal() throws {
    try withImportDirectory { directory in
        let original = try diagnosticJSON("skipped-train")
        let url = directory.appendingPathComponent("original.pyetgr")
        try original.write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(url)
        workspace.session.saveService.save(to: url)
        #expect(try Data(contentsOf: url) == original)
        #expect(workspace.session.lastConfirmedSave == nil)
    }
}

@Test @MainActor func importSafetyWrongTrainContainerMustNotReplaceCurrentSession() throws {
    try withImportDirectory { directory in
        let url = directory.appendingPathComponent("invalid.pyetgr")
        try Data(#"{"line":{"name":"bad","stations":[]},"trains":{"G1":{}}}"#.utf8).write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.addTrain()
        let identity = workspace.session.documentID, revision = workspace.session.revision
        let before = try QETRCFileEncoder.encode(workspace.document)
        workspace.open(url)
        #expect(workspace.session.documentID == identity && workspace.session.revision == revision)
        #expect(try QETRCFileEncoder.encode(workspace.document) == before)
        #expect(workspace.session.canUndo && workspace.status.contains("无法读取"))
    }
}

@Test(arguments: ["normal", "unknown-passenger", "legacy", "conflict", "skipped-train", "skipped-stop", "defaulted-time"])
@MainActor func importSafetyDiagnosticPolicyAndSessionProvenance(_ name: String) throws {
    try withImportDirectory { directory in
        let fixture = try #require(importFixture("diagnostics").first { $0["name"] as? String == name })
        let url = directory.appendingPathComponent("input.pyetgr")
        let input = try diagnosticJSON(name)
        try input.write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(url)
        let expected = fixture["codes"] as! [String]
        #expect(Set(workspace.session.importDiagnostics.map(\.code.rawValue)) == Set(expected))
        #expect(workspace.session.importSafetyPolicy == ((fixture["requiresSaveAs"] as! Bool) ? .requiresSaveAs : .allowsOriginalOverwrite))
        #expect(workspace.session.importMetadata?.source.url == url.standardizedFileURL)
        #expect(!workspace.isDirty && workspace.sourceURL == url)
        if !expected.isEmpty { #expect(workspace.status.contains("导入提示")) }
        let root = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(workspace.document)) as? [String: Any])
        #expect(root["importMetadata"] == nil && root["importDiagnostics"] == nil)
        if name == "unknown-passenger" {
            #expect(workspace.document.trains[0].passenger == 77)
            workspace.session.saveService.save(to: url)
            #expect(workspace.session.lastConfirmedSave != nil)
            let reopened = try DocumentLoadService.load(from: url)
            #expect(reopened.document.trains[0].passenger == 77)
        }
        if name == "legacy" {
            workspace.save()
            let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            #expect(root["type_regex"] == nil && (root["config"] as? [String: Any])?["type_regex"] != nil)
        }
    }
}

@Test func importSafetyUnknownDiagnosticDefaultsToProtectedRegardlessOfSeverity() {
    let future = ImportDiagnostic(severity: .warning, code: .init(rawValue: "futureUnrecognizedLoss"), path: "$", message: "future")
    #expect(ImportSafetyPolicy.evaluate([future]) == .requiresSaveAs)
    #expect(ImportSafetyPolicy.evaluate([]) == .allowsOriginalOverwrite)
    #expect(ImportSafetyPolicy.evaluate([.init(severity: .warning, code: .unknownPassenger, path: "$", message: "preserved")]) == .allowsOriginalOverwrite)
}

@Test(arguments: Array(0..<37))
@MainActor func importSafetyMalformedStructureHasExactPathAndLeavesOldSessionIntact(_ index: Int) throws {
    try withImportDirectory { directory in
        let fixture = try importFixture("invalid-structures")[index]
        let url = directory.appendingPathComponent("invalid.pyetgr")
        try JSONSerialization.data(withJSONObject: #require(fixture["document"])).write(to: url)
        do {
            _ = try DocumentLoadService.load(from: url)
            Issue.record("expected structural rejection: \(fixture["name"]!)")
        } catch let error as ImportStructureValidator.InvalidStructure {
            #expect(error.path == (fixture["path"] as? String))
        }
        let workspace = DiagramWorkspace(document: .preview)
        workspace.addPage(); workspace.addTrain(); workspace.undo()
        workspace.selectedTrainID = workspace.document.trains.first?.id
        workspace.searchText = "keep"; workspace.scale = 2
        workspace.sourceURL = directory.appendingPathComponent("current.pyetgr")
        let owner = workspace.session, state = workspace.windowState
        let id = owner.documentID, revision = owner.revision, checkpoint = owner.savedStateID
        let bytes = try QETRCFileEncoder.encode(workspace.document)
        let selection = workspace.selectedTrainID, page = workspace.selectedPageID, railway = workspace.selectedRailwayName
        let source = workspace.sourceURL, metadata = owner.importMetadata
        workspace.open(url)
        #expect(workspace.session === owner && workspace.windowState === state)
        #expect(owner.documentID == id && owner.revision == revision && owner.savedStateID == checkpoint)
        #expect(owner.canUndo && owner.canRedo && owner.importMetadata == metadata)
        #expect(workspace.sourceURL == source && workspace.selectedTrainID == selection)
        #expect(workspace.selectedPageID == page && workspace.selectedRailwayName == railway)
        #expect(workspace.scale == 2 && workspace.searchText == "keep" && workspace.status.contains("无法读取"))
        #expect(try QETRCFileEncoder.encode(workspace.document) == bytes)
    }
}

@Test(arguments: ["missing", "empty-containers", "nested-defaults"])
@MainActor func importSafetyLegalDefaultsZeroAndUnknownFieldsRemainAllowed(_ name: String) throws {
    try withImportDirectory { directory in
        let fixture = try #require(importFixture("valid-defaults").first { $0["name"] as? String == name })
        let url = directory.appendingPathComponent("legal.pyetgr")
        try JSONSerialization.data(withJSONObject: #require(fixture["document"])).write(to: url)
        let loaded = try DocumentLoadService.load(from: url)
        #expect(loaded.metadata.policy == .allowsOriginalOverwrite && loaded.metadata.diagnostics.isEmpty)
        let encoded = try QETRCFileEncoder.encode(loaded.document)
        if name == "missing" {
            let root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            #expect((root["extension"] as? [String: Any])?["keep"] != nil)
        }
        if name == "nested-defaults" {
            let root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            let train = try #require((root["trains"] as? [[String: Any]])?.first)
            #expect((train["UI"] as? [String: Any])?["LineWidth"] as? Int == 0)
            #expect((train["UI"] as? [String: Any])?["LineStyle"] as? Int == 0)
        }
    }
}

@Test @MainActor func importSafetyOrdinarySaveRedirectsToSafeDestinationAndProtectsOriginalAfterward() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("source.pyetgr"), copy = directory.appendingPathComponent("copy.pyetgr")
        let input = try diagnosticJSON("skipped-stop")
        try input.write(to: source)
        var choices = 0
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in choices += 1; complete(copy) })
        workspace.open(source)
        let metadata = workspace.session.importMetadata
        workspace.addTrain()
        workspace.save()
        #expect(choices == 1 && workspace.sourceURL == copy && !workspace.isDirty)
        #expect(workspace.session.importMetadata == metadata)
        #expect(try Data(contentsOf: source) == input)
        workspace.addTypeRule(); workspace.save()
        #expect(choices == 1 && !workspace.isDirty)
        var blocked = false
        workspace.session.saveService.save(to: source) { if case .failure = $0 { blocked = true } }
        #expect(blocked && workspace.sourceURL == copy && workspace.session.importMetadata == metadata)
        #expect(try Data(contentsOf: source) == input)
    }
}

@Test @MainActor func importSafetySaveAsReSelectingOriginalOrCancellingPreservesState() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("source.pyetgr")
        let bytes = try diagnosticJSON("defaulted-time")
        try bytes.write(to: source)
        var chosen: URL? = source
        let workspace = DiagramWorkspace(document: .preview, saveDestinationPicker: { _, complete in complete(chosen) })
        workspace.open(source); workspace.addTrain()
        let revision = workspace.session.revision, checkpoint = workspace.session.savedStateID
        let metadata = workspace.session.importMetadata
        workspace.saveAs()
        #expect(workspace.status.contains("原始文件") && workspace.session.lastConfirmedSave == nil)
        #expect(workspace.session.revision == revision && workspace.session.savedStateID == checkpoint)
        #expect(workspace.sourceURL == source && workspace.isDirty && workspace.session.canUndo)
        chosen = nil; workspace.save()
        #expect(workspace.sourceURL == source && workspace.session.importMetadata == metadata)
        #expect(workspace.session.lastConfirmedSave == nil && workspace.isDirty)
        #expect(try Data(contentsOf: source) == bytes)
    }
}

@Test(arguments: ["same", "normalized", "symlink", "hardlink", "parent-symlink", "symlink-dotdot"])
@MainActor func importSafetyConfirmedAliasesCannotBypassSaveOrExport(_ alias: String) throws {
    try withImportDirectory { directory in
        let real = directory.appendingPathComponent("real")
        let child = real.appendingPathComponent("child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        let source = real.appendingPathComponent("source.pyetgr")
        let bytes = try diagnosticJSON("skipped-train")
        try bytes.write(to: source)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(source)
        let target: URL
        switch alias {
        case "normalized": target = real.appendingPathComponent("child/../source.pyetgr")
        case "symlink":
            target = directory.appendingPathComponent("symbol.pyetgr")
            try FileManager.default.createSymbolicLink(at: target, withDestinationURL: source)
        case "hardlink":
            target = directory.appendingPathComponent("hard.pyetgr")
            try FileManager.default.linkItem(at: source, to: target)
        case "parent-symlink":
            let parent = directory.appendingPathComponent("parent")
            try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: real)
            target = parent.appendingPathComponent("source.pyetgr")
        case "symlink-dotdot":
            let parent = directory.appendingPathComponent("alias-child")
            try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: child)
            target = parent.appendingPathComponent("../source.pyetgr")
        default: target = source
        }
        var blocked = false
        workspace.session.saveService.save(to: target) {
            if case .failure(let error) = $0, case ImportSafetyError.protectedOriginal = error { blocked = true }
        }
        #expect(blocked && workspace.session.lastConfirmedSave == nil)
        #expect(throws: ImportSafetyError.self) { try workspace.writeExport(Data("export".utf8), to: target) }
        #expect(try Data(contentsOf: source) == bytes)
    }
}

@Test(arguments: ["trc", "trf", "csv", "png", "pdf", "json", "pyetgr"])
@MainActor func importSafetyAllExportPayloadsRespectOriginalAfterSaveAs(_ format: String) throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("original.\(format)")
        // Load JSON with an extension other than trc, then give the original an
        // alias with each export extension; the guard is independent of payload.
        let loaded = directory.appendingPathComponent("loaded.pyetgr")
        let bytes = try diagnosticJSON("conflict")
        try bytes.write(to: loaded)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(loaded)
        try FileManager.default.linkItem(at: loaded, to: source)
        let copy = directory.appendingPathComponent("copy.pyetgr")
        workspace.session.saveService.save(to: copy)
        let revision = workspace.session.revision, checkpoint = workspace.session.savedStateID
        #expect(throws: (any Error).self) { try workspace.writeExport(Data("export payload".utf8), to: source) }
        #expect(workspace.session.revision == revision && workspace.session.savedStateID == checkpoint)
        #expect(workspace.sourceURL == copy && workspace.session.importSafetyPolicy == .requiresSaveAs)
        #expect(try Data(contentsOf: loaded) == bytes)
        try workspace.writeExport(Data("safe projection".utf8), to: directory.appendingPathComponent("safe.\(format)"))
        #expect(workspace.session.savedStateID == checkpoint)
    }
}

@Test @MainActor func importSafetyNewOpenUndoRedoAndDirectEditsKeepCorrectMetadataScope() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("protected.pyetgr"), normal = directory.appendingPathComponent("normal.pyetgr")
        try diagnosticJSON("skipped-train").write(to: source)
        try diagnosticJSON("normal").write(to: normal)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(source)
        let metadata = workspace.session.importMetadata
        workspace.addPage(); workspace.undo(); workspace.redo()
        workspace.document.note = "direct"
        #expect(workspace.session.importMetadata == metadata)
        workspace.open(normal)
        #expect(workspace.session.importSafetyPolicy == .allowsOriginalOverwrite)
        #expect(workspace.session.importMetadata?.source.url == normal)
        #expect(try !workspace.session.isProtectedImportSource(source))
        workspace.open(source); workspace.newDiagram()
        #expect(workspace.session.importMetadata == nil && workspace.session.importDiagnostics.isEmpty)
        #expect(workspace.session.importSafetyPolicy == .allowsOriginalOverwrite && !workspace.isDirty)
    }
}

@Test @MainActor func importSafetyWriteBoundaryRechecksAliasAfterEncoding() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("source.pyetgr"), target = directory.appendingPathComponent("safe.pyetgr")
        let bytes = try diagnosticJSON("conflict")
        try bytes.write(to: source)
        var writes = 0
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(encode: { document in
            try FileManager.default.createSymbolicLink(at: target, withDestinationURL: source)
            return try QETRCFileEncoder.encode(document)
        }, writeAtomically: { _, _ in writes += 1 }))
        workspace.open(source)
        var blocked = false
        workspace.session.saveService.save(to: target) { if case .failure = $0 { blocked = true } }
        #expect(blocked && writes == 0 && workspace.session.lastConfirmedSave == nil)
        #expect(try Data(contentsOf: source) == bytes)
    }
}

@Test(arguments: ["syntax", "empty", "array", "missing"])
@MainActor func importSafetyParseOrIOFailurePreservesAlreadyProtectedSession(_ failure: String) throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("source.pyetgr"), invalid = directory.appendingPathComponent("invalid.pyetgr")
        let input = try diagnosticJSON("defaulted-time")
        try input.write(to: source)
        if failure != "missing" { try Data((failure == "syntax" ? "{" : failure == "empty" ? "{}" : "[]").utf8).write(to: invalid) }
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(source); workspace.addPage(); workspace.addTrain(); workspace.undo()
        let metadata = workspace.session.importMetadata, revision = workspace.session.revision
        let id = workspace.session.documentID, checkpoint = workspace.session.savedStateID
        let bytes = try QETRCFileEncoder.encode(workspace.document)
        workspace.open(invalid)
        #expect(workspace.session.importMetadata == metadata && workspace.session.revision == revision)
        #expect(workspace.session.documentID == id && workspace.session.savedStateID == checkpoint)
        #expect(workspace.session.canUndo && workspace.session.canRedo && workspace.sourceURL == source)
        #expect(try QETRCFileEncoder.encode(workspace.document) == bytes)
        #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(source) }
        #expect(try Data(contentsOf: source) == input)
    }
}

@Test(arguments: ["renamed", "retargeted-link"])
@MainActor func importSafetyCapturedAndLiveSourceIdentityBothRemainProtected(_ change: String) throws {
    try withImportDirectory { directory in
        let original = directory.appendingPathComponent("original.pyetgr"), moved = directory.appendingPathComponent("moved.pyetgr")
        let bytes = try diagnosticJSON("skipped-train")
        try bytes.write(to: original)
        let workspace = DiagramWorkspace(document: .preview)
        if change == "renamed" {
            workspace.open(original)
            try FileManager.default.moveItem(at: original, to: moved)
            #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(moved) }
            #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(original) }
        } else {
            let link = directory.appendingPathComponent("source-link.pyetgr")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
            workspace.open(link)
            try diagnosticJSON("normal").write(to: moved)
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: moved)
            #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(original) }
            #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(link) }
            #expect(throws: ImportSafetyError.self) { try workspace.session.validateWriteTarget(moved) }
        }
    }
}

@Test @MainActor func importSafetyRejectedSaveDoesNotEncodeAndFIFOContinuesToSafeCopy() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("original.pyetgr"), copy = directory.appendingPathComponent("safe.pyetgr")
        let original = try diagnosticJSON("skipped-train")
        try original.write(to: source)
        var encodings = 0, writes = 0
        let workspace = DiagramWorkspace(document: .preview, saveDependencies: .init(encode: { document in
            encodings += 1; return try QETRCFileEncoder.encode(document)
        }, writeAtomically: { data, url in writes += 1; try data.write(to: url, options: .atomic) }))
        workspace.open(source); workspace.addTrain()
        let revision = workspace.session.revision
        var events: [String] = []
        workspace.session.saveService.save(to: source) { result in
            if case .failure(let error) = result, case ImportSafetyError.protectedOriginal = error { events.append("protected") }
            workspace.session.saveService.save(to: copy) { result in
                if case .success = result { events.append("saved") }
            }
        }
        #expect(events == ["protected", "saved"] && encodings == 1 && writes == 1)
        #expect(workspace.sourceURL == copy && !workspace.isDirty && workspace.session.revision == revision)
        #expect(workspace.session.canUndo && workspace.session.lastConfirmedSave?.sequence == 2)
        #expect(try Data(contentsOf: source) == original)
    }
}

@Test @MainActor func importSafetyLifecycleSaveAdapterSelectsSafeDestinationWithoutChangingDecisionSemantics() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("original.pyetgr"), copy = directory.appendingPathComponent("safe.pyetgr")
        let original = try diagnosticJSON("conflict")
        try original.write(to: source)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(source); workspace.addTrain()
        let session = workspace.session
        let request = DocumentLifecycleRequest(id: UUID(), windowID: UUID(), sessionID: ObjectIdentifier(session),
            documentID: session.documentID, revision: session.revision, intent: .closeWindow, phase: .saving)
        var choices = 0, saved = false
        let adapter = DocumentLifecycleSaveAdapter(chooseDestination: { _, _, complete in choices += 1; complete(copy) })
        adapter.save(session: session, request: request, isCurrent: { true }) { outcome in
            if case .saved(let result) = outcome { saved = result.confirmation == .currentRevision }
        }
        #expect(choices == 1 && saved && !session.isDirty && session.sourceURL == copy)
        #expect(session.importSafetyPolicy == .requiresSaveAs && session.importMetadata?.source.url == source)
        #expect(try Data(contentsOf: source) == original)
    }
}

@Test @MainActor func importSafetyUnknownDiagnosticAlsoEnforcesPhysicalWriteBoundary() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("original.pyetgr")
        let original = try diagnosticJSON("normal")
        try original.write(to: source)
        let diagnostic = ImportDiagnostic(severity: .warning, code: .init(rawValue: "future-code"), path: "$", message: "unknown")
        let session = DocumentSession(document: .preview)
        session.replaceDocument(.preview, importMetadata: .init(diagnostics: [diagnostic], source: try ImportedDocumentSource(url: source),
                                                                policy: .evaluate([diagnostic])))
        var blocked = false
        session.saveService.save(to: source) { result in
            if case .failure(let error) = result, case ImportSafetyError.protectedOriginal = error { blocked = true }
        }
        #expect(blocked && session.lastConfirmedSave == nil && !session.isDirty)
        #expect(try Data(contentsOf: source) == original)
    }
}

@Test(arguments: ["missing", "empty", "rules-only", "color-only", "line-only", "explicit-zero", "global-inheritance", "transparent"])
@MainActor func importSafetyLoadSaveRetainsS1SparseConfigAndPartialPens(_ name: String) throws {
    try withImportDirectory { directory in
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Compatibility/qt-sparse-type-configs.json")
        let cases = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [[String: Any]])
        let config = try #require(cases.first { $0["name"] as? String == name }?["config"] as? [String: Any])
        let pen: [String: Any] = ["Color": "#fedcba", "LineWidth": 0, "LineStyle": 0, "extension_pen": "keep"]
        let root: [String: Any] = ["line": ["name": "sparse", "stations": []], "config": config, "extension_root": ["keep": true],
            "trains": [["checi": ["G1", "", ""], "type": "客运测试", "passenger": 1, "UI": pen, "timetable": []]]]
        let source = directory.appendingPathComponent("sparse.pyetgr")
        try JSONSerialization.data(withJSONObject: root).write(to: source)
        let workspace = DiagramWorkspace(document: .preview)
        workspace.open(source)
        #expect(workspace.session.importDiagnostics.isEmpty && workspace.session.importSafetyPolicy == .allowsOriginalOverwrite)
        workspace.save()
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: source)) as? [String: Any])
        let savedConfig = try #require(saved["config"] as? [String: Any])
        let savedPen = try #require((saved["trains"] as? [[String: Any]])?.first?["UI"] as? [String: Any])
        #expect(NSDictionary(dictionary: savedConfig).isEqual(to: config))
        #expect(NSDictionary(dictionary: savedPen).isEqual(to: pen))
        #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
        #expect(!workspace.isDirty && workspace.session.lastConfirmedSave != nil)
    }
}

@Test @MainActor func importSafetyProtectionIsSessionLocalNotACrossWindowRegistry() throws {
    try withImportDirectory { directory in
        let source = directory.appendingPathComponent("original.pyetgr")
        try diagnosticJSON("skipped-train").write(to: source)
        let first = DiagramWorkspace(document: .preview)
        first.open(source)
        let second = DiagramWorkspace(document: .preview)
        #expect(try first.session.isProtectedImportSource(source))
        #expect(try !second.session.isProtectedImportSource(source))
        // No write through the second session: this explicitly records E3's
        // remaining boundary instead of claiming cross-window exclusion.
        #expect(first.session !== second.session && second.session.importMetadata == nil)
    }
}
