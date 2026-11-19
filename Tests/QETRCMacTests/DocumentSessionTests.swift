import Foundation
import Observation
import SwiftUI
import Testing
import os
@testable import QETRCMac

@Test @MainActor func documentSessionOwnsValueSnapshotsIndependently() {
    var input = DiagramDocument.preview
    let session = DocumentSession(document: input)
    let originalNumber = input.trains[0].number
    input.trains[0].number = "input-only"
    #expect(session.document.trains[0].number == originalNumber)

    var snapshot = session.document
    snapshot.trains[0].number = "snapshot-only"
    snapshot.pages[0].note = "snapshot note"
    #expect(session.document.trains[0].number == originalNumber)
    #expect(session.document.pages[0].note != "snapshot note")

    session.document.trains[0].number = "session-only"
    #expect(snapshot.trains[0].number == "snapshot-only")
    #expect(input.trains[0].number == "input-only")
}

@Test @MainActor func documentSessionPublishesNestedMutations() {
    let session = DocumentSession(document: .preview)
    let notifications = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking {
        _ = session.document.trains[0].number
    } onChange: {
        notifications.withLock { $0 += 1 }
    }
    session.document.trains[0].number = "observed"
    #expect(notifications.withLock { $0 } == 1)
    #expect(session.document.trains[0].number == "observed")
}

@Test @MainActor func documentSessionReplacementPublishesAndRetainsSnapshot() {
    let session = DocumentSession(document: .preview)
    let snapshot = session.document
    let notifications = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking {
        _ = session.document.title
    } onChange: {
        notifications.withLock { $0 += 1 }
    }
    var replacement = DiagramDocument.preview
    replacement.title = "replacement"
    session.document = replacement
    #expect(notifications.withLock { $0 } == 1)
    #expect(session.document.title == "replacement")
    #expect(snapshot.title != "replacement")
}

@Test @MainActor func workspaceSessionForwardsReplacementAndNestedWriteback() {
    let workspace = DiagramWorkspace(document: .preview)
    let owner = workspace.session
    owner.document.title = "from session"
    #expect(workspace.document.title == "from session")

    workspace.document.title = "from workspace"
    #expect(owner.document.title == "from workspace")
    workspace.document.trains[0].tags.append("nested write")
    #expect(owner.document.trains[0].tags == workspace.document.trains[0].tags)
    #expect(owner.document.trains[0].tags.contains("nested write"))

    func edit(_ document: inout DiagramDocument) {
        document.pages[0].note = "inout write"
        document.trains.removeLast()
    }
    let count = owner.document.trains.count
    edit(&workspace.document)
    #expect(owner.document.pages[0].note == "inout write")
    #expect(owner.document.trains.count == count - 1)

    var replacement = DiagramDocument.preview
    replacement.title = "replacement through facade"
    workspace.document = replacement
    #expect(workspace.session === owner)
    #expect(owner.document.title == replacement.title)
    #expect(owner.document.trains.count == replacement.trains.count)
}

@Test @MainActor func workspaceSessionObservationWorksInBothDirections() {
    let workspace = DiagramWorkspace(document: .preview)
    let fromSession = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking {
        _ = workspace.selectedTrain
        _ = workspace.document.trains[0].number
    } onChange: {
        fromSession.withLock { $0 += 1 }
    }
    workspace.session.document.trains[0].number = "session edit"
    #expect(fromSession.withLock { $0 } == 1)
    #expect(workspace.filteredTrains[0].number == "session edit")

    let fromWorkspace = OSAllocatedUnfairLock(initialState: 0)
    withObservationTracking {
        _ = workspace.session.document.trains[0].passenger
    } onChange: {
        fromWorkspace.withLock { $0 += 1 }
    }
    let id = workspace.document.trains[0].id
    workspace.updateTrainPresentation(id: id, passenger: 2)
    #expect(fromWorkspace.withLock { $0 } == 1)
    #expect(workspace.session.document.trains[0].passenger == 2)
}

@Test @MainActor func workspaceSessionSwiftUIBindingsWriteBackToOwner() {
    let workspace = DiagramWorkspace(document: .preview)
    let binding = Bindable(workspace).document
    binding.title.wrappedValue = "bound title"
    binding.trains[0].number.wrappedValue = "bound train"
    #expect(workspace.session.document.title == "bound title")
    #expect(workspace.session.document.trains[0].number == "bound train")
    workspace.session.document.title = "owner changed"
    #expect(binding.title.wrappedValue == "owner changed")
}

@Test @MainActor func workspaceSessionPreservesInitializationTagNormalization() {
    var input = DiagramDocument.preview
    input.trains[0].tags = ["S2-A 初始化标签"]
    let workspace = DiagramWorkspace(document: input)
    #expect(workspace.session.document.tagDefinitions.contains { $0.name == "S2-A 初始化标签" })
    #expect(!input.tagDefinitions.contains { $0.name == "S2-A 初始化标签" })
    #expect(!workspace.isDirty)
}

@Test @MainActor func workspaceSessionStateRemainsWindowLocal() throws {
    let input = DiagramDocument.preview
    let first = DiagramWorkspace(document: input)
    let second = DiagramWorkspace(document: input)
    #expect(first.session !== second.session)
    let before = try QETRCFileEncoder.encode(first.session.document)
    first.selectedTrainID = input.trains[0].id
    first.searchText = "window filter"
    first.scale = 2
    first.isInspectorVisible = false
    #expect(try QETRCFileEncoder.encode(first.session.document) == before)
    #expect(!first.isDirty && !second.isDirty)
    #expect(second.searchText.isEmpty && second.scale == 1 && second.isInspectorVisible)
    first.addTrain()
    #expect(first.session.document.trains.count == input.trains.count + 1)
    #expect(second.session.document.trains.count == input.trains.count)
    second.undo()
    #expect(second.session.document.trains.count == input.trains.count)
}

@Test @MainActor func workspaceSessionCommandsUndoRedoUseSameOwner() {
    let workspace = DiagramWorkspace(document: .preview)
    let owner = workspace.session
    let original = owner.document
    let id = original.trains[0].id
    let newPassenger = original.trains[0].passenger == 2 ? 0 : 2
    workspace.updateTrainPresentation(id: id, passenger: newPassenger)
    #expect(owner.document.trains[0].passenger == newPassenger)
    workspace.undo()
    #expect(owner.document.trains[0].passenger == original.trains[0].passenger)
    #expect(workspace.selectedTrainID == nil && !workspace.isDirty)
    #expect(owner.currentStateID == owner.savedStateID)
    workspace.redo()
    #expect(owner.document.trains[0].passenger == newPassenger)
    #expect(workspace.session === owner)
    workspace.undo()
    workspace.addTrain()
    let count = owner.document.trains.count
    workspace.redo()
    #expect(owner.document.trains.count == count)
    #expect(owner.document.trains[0].passenger == original.trains[0].passenger)
}

private func withSessionTestDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s2a-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@Test @MainActor func workspaceSessionSuccessfulOpenReplacesSameOwnerAndClearsHistory() throws {
    try withSessionTestDirectory { directory in
        let url = directory.appendingPathComponent("opened.pyetgr")
        try Data(#"{"line":{"name":"opened railway","stations":[]},"trains":[]}"#.utf8).write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        let owner = workspace.session
        workspace.addTrain()
        workspace.requestOpen(url)
        #expect(workspace.isOpenConfirmationPresented)
        #expect(owner.document.railway.name != "opened railway")
        workspace.confirmOpenDiscardingChanges()
        #expect(workspace.session === owner)
        #expect(owner.document.railway.name == "opened railway")
        #expect(owner.document.trains.isEmpty)
        #expect(workspace.sourceURL == url && !workspace.isDirty)
        #expect(workspace.pendingOpenURL == nil && !workspace.isOpenConfirmationPresented)
        workspace.undo()
        workspace.redo()
        #expect(owner.document.railway.name == "opened railway")
        #expect(!workspace.isDirty)
    }
}

@Test @MainActor func workspaceSessionFailedOpenRetainsDocumentAndHistory() throws {
    try withSessionTestDirectory { directory in
        let url = directory.appendingPathComponent("invalid.pyetgr")
        try Data("{}".utf8).write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        let owner = workspace.session
        let originalCount = owner.document.trains.count
        workspace.addTrain()
        let before = try QETRCFileEncoder.encode(owner.document)
        workspace.open(url)
        #expect(workspace.session === owner)
        #expect(try QETRCFileEncoder.encode(owner.document) == before)
        #expect(workspace.sourceURL == nil && workspace.isDirty)
        #expect(workspace.status.contains("无法读取"))
        workspace.undo()
        #expect(owner.document.trains.count == originalCount)
        workspace.redo()
        #expect(owner.document.trains.count == originalCount + 1)
    }
}

@Test @MainActor func workspaceSessionNewDocumentRetainsOwnerAndResetsHistory() {
    let workspace = DiagramWorkspace(document: .preview)
    let owner = workspace.session
    workspace.sourceURL = URL(fileURLWithPath: "/not-written/s2a.pyetgr")
    workspace.addTrain()
    workspace.newDiagram()
    #expect(workspace.session === owner)
    #expect(owner.document.trains.count == DiagramDocument.preview.trains.count)
    #expect(workspace.sourceURL == nil && !workspace.isDirty)
    #expect(workspace.selectedTrainID == nil)
    #expect(workspace.selectedPageID == owner.document.pages.first?.id)
    let beforeCount = owner.document.trains.count
    workspace.undo()
    workspace.redo()
    #expect(owner.document.trains.count == beforeCount && !workspace.isDirty)
}

@Test @MainActor func workspaceSessionSaveUsesLatestValueAndKeepsUndoHistory() throws {
    try withSessionTestDirectory { directory in
        let url = directory.appendingPathComponent("saved.pyetgr")
        let workspace = DiagramWorkspace(document: .preview)
        let owner = workspace.session
        let id = owner.document.trains[0].id
        let originalPassenger = owner.document.trains[0].passenger
        let newPassenger = originalPassenger == 2 ? 0 : 2
        workspace.sourceURL = url
        workspace.updateTrainPresentation(id: id, passenger: newPassenger)
        workspace.save()
        let saved = try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "saved")
        #expect(saved.trains[0].passenger == newPassenger)
        #expect(workspace.session === owner && !workspace.isDirty)
        #expect(workspace.sourceURL == url)
        workspace.undo()
        #expect(owner.document.trains[0].passenger == originalPassenger && workspace.isDirty)
        workspace.redo()
        #expect(owner.document.trains[0].passenger == newPassenger && !workspace.isDirty)
        #expect(owner.currentStateID == owner.savedStateID)
        #expect(try QETRCFileDecoder.decode(Data(contentsOf: url), fallbackName: "saved").trains[0].passenger == newPassenger)
    }
}

@Test @MainActor func workspaceSessionFailedSaveRetainsDirtyDocumentAndHistory() throws {
    try withSessionTestDirectory { directory in
        // Writing a document over an existing directory deterministically fails,
        // without relying on POSIX permissions or touching a user file.
        let workspace = DiagramWorkspace(document: .preview)
        let owner = workspace.session
        workspace.addTrain()
        workspace.sourceURL = directory
        let before = try QETRCFileEncoder.encode(owner.document)
        workspace.save()
        #expect(workspace.status.contains("保存失败"))
        #expect(workspace.isDirty && workspace.sourceURL == directory)
        #expect(workspace.session === owner)
        #expect(try QETRCFileEncoder.encode(owner.document) == before)
        workspace.undo()
        #expect(owner.document.trains.count == DiagramDocument.preview.trains.count)
        workspace.redo()
        #expect(try QETRCFileEncoder.encode(owner.document) == before)
    }
}

@Test @MainActor func workspaceSessionPreservesS1SparseMetadataAcrossSaveUndoRedo() throws {
    try withSessionTestDirectory { directory in
        let url = directory.appendingPathComponent("sparse.pyetgr")
        let input = Data(##"{"line":{"name":"sparse","stations":[]},"config":{"type_regex":[["客运测试","^G",true]],"default_colors":{"客运测试":"#123456"},"default_keche_width":2.75},"trains":[{"checi":["G1","",""],"type":"客运测试","UI":{"Color":"#fedcba","LineWidth":0,"LineStyle":0},"timetable":[]}],"extension_root":{"keep":true}}"##.utf8)
        try input.write(to: url)
        let workspace = DiagramWorkspace(document: .preview)
        let owner = workspace.session
        workspace.open(url)
        workspace.updateTypeStyle(named: "客运测试", colorHex: "#2468AC")
        workspace.undo()
        #expect(owner.document.typeStyles["客运测试"]?.colorHex == "#123456")
        workspace.redo()
        #expect(owner.document.typeStyles["客运测试"]?.colorHex == "#2468AC")
        workspace.save()
        let data = try Data(contentsOf: url)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let config = try #require(root["config"] as? [String: Any])
        #expect(config["line_styles"] == nil)
        #expect((root["extension_root"] as? [String: Bool])?["keep"] == true)
        let trains = try #require(root["trains"] as? [[String: Any]])
        let ui = try #require(trains[0]["UI"] as? [String: Any])
        #expect(ui["Color"] as? String == "#fedcba")
        #expect(ui["LineWidth"] as? Double == 0)
        #expect(ui["LineStyle"] as? Int == 0)
        let reopened = try QETRCFileDecoder.decode(data, fallbackName: "reopened")
        #expect(reopened.trains[0].lineWidth == 2.75)
        #expect(reopened.trains[0].lineStyle == 0)
        #expect(workspace.session === owner && !workspace.isDirty)
    }
}
