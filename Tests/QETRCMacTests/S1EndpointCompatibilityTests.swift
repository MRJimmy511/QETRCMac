import Foundation
import Testing
@testable import QETRCMac

private let endpointCases = ["missing-both", "missing-start", "missing-end", "empty", "explicit-nonlocal", "explicit-matching", "empty-start"]
private let endpointFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Fixtures/Compatibility/s1-endpoints.json")

private func endpointRoot(_ name: String) throws -> [String: Any] {
    var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: endpointFixture)) as? [String: Any])
    var trains = try #require(root["trains"] as? [[String: Any]])
    switch name {
    case "missing-both": break
    case "missing-start": trains[0]["zdz"] = "丁"
    case "missing-end": trains[0]["sfz"] = "甲"
    case "empty": trains[0]["sfz"] = ""; trains[0]["zdz"] = ""
    case "explicit-nonlocal": trains[0]["sfz"] = "跨线始发"; trains[0]["zdz"] = "跨线终到"
    case "explicit-matching": trains[0]["sfz"] = "甲"; trains[0]["zdz"] = "丁"
    case "empty-start": trains[0]["sfz"] = ""; trains[0]["zdz"] = "丁"
    default: Issue.record("Unknown endpoint fixture \(name)")
    }
    root["trains"] = trains
    return root
}

private func endpointDecode(_ root: [String: Any]) throws -> DiagramDocument {
    try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "端点兼容")
}

private func endpointDirectory(_ name: String) throws -> URL {
    let root = ProcessInfo.processInfo.environment["QETRC_ENDPOINT_EVIDENCE"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-endpoints-\(UUID())")
    let directory = root.appendingPathComponent(name, isDirectory: true)
    // A prior run must never be silently overwritten; evidence roots differ per run.
    guard !FileManager.default.fileExists(atPath: directory.path) else {
        throw CocoaError(.fileWriteFileExists)
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func endpointWrite(_ root: [String: Any], to url: URL) throws {
    try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .withoutOverwriting)
}

@MainActor private func endpointSave(_ session: DocumentSession, to url: URL) throws -> [String: Any] {
    var result: Result<DocumentSaveResult, Error>?
    session.saveService.save(to: url) { result = $0 }
    _ = try #require(result).get()
    #expect(!session.isDirty)
    return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

@MainActor private func endpointAssert(_ document: DiagramDocument, start: String, end: String) throws {
    let train = try #require(document.trains.first)
    #expect(train.origin == start)
    #expect(train.destination == end)
    // Check effective business counts, not only JSON or train quantity.
    let counts = DiagramAnalysis.intervalPairCounts(on: document.railway, trains: document.trains,
        centerStation: "甲", asSource: true, allRailways: document.railways)
    let row = try #require(counts.first { $0.station == "丁" })
    #expect(row.startCount == (start == "甲" ? 1 : 0))
    #expect(row.endCount == (end == "丁" ? 1 : 0))
}

@Test(arguments: endpointCases) @MainActor
func close001MissingAndExplicitEndpointsSurviveNoEditSave(_ name: String) throws {
    let root = try endpointRoot(name)
    let original = try #require((root["trains"] as? [[String: Any]])?.first)
    let start = original["sfz"] as? String ?? "", end = original["zdz"] as? String ?? ""
    let directory = try endpointDirectory("no-edit-\(name)")
    try endpointWrite(root, to: directory.appendingPathComponent("input.pyetgr"))
    let document = try endpointDecode(root)
    try endpointAssert(document, start: start, end: end)
    let session = DocumentSession(document: document, fileRegistry: OpenDocumentRegistry())
    let saved = try endpointSave(session, to: directory.appendingPathComponent("no-edit.pyetgr"))
    let train = try #require((saved["trains"] as? [[String: Any]])?.first)
    #expect(train["sfz"] as? String == start)
    #expect(train["zdz"] as? String == end)
    try endpointAssert(endpointDecode(saved), start: start, end: end)
}

@Test(arguments: endpointCases) @MainActor
func close001UnrelatedPresentationEditDoesNotDeclareEndpoints(_ name: String) throws {
    let root = try endpointRoot(name)
    let original = try #require((root["trains"] as? [[String: Any]])?.first)
    let start = original["sfz"] as? String ?? "", end = original["zdz"] as? String ?? ""
    let directory = try endpointDirectory("presentation-\(name)")
    try endpointWrite(root, to: directory.appendingPathComponent("input.pyetgr"))
    let workspace = DiagramWorkspace(document: try endpointDecode(root))
    let id = workspace.document.trains[0].id
    workspace.selectedTrainID = id
    let originalState = workspace.session.currentStateID
    workspace.updateTrainPresentation(id: id, number: "端点未声明-编辑")
    let editedState = workspace.session.currentStateID
    #expect(editedState != originalState)
    let saved = try endpointSave(workspace.session, to: directory.appendingPathComponent("edited.pyetgr"))
    try endpointAssert(endpointDecode(saved), start: start, end: end)
    workspace.undo()
    #expect(workspace.session.currentStateID == originalState)
    try endpointAssert(workspace.document, start: start, end: end)
    workspace.redo()
    #expect(workspace.session.currentStateID == editedState)
    #expect(workspace.document.trains[0].number == "端点未声明-编辑")
    try endpointAssert(workspace.document, start: start, end: end)
}

@Test(arguments: ["missing-both", "missing-start", "explicit-nonlocal"]) @MainActor
func close001UnrelatedTimetableFieldsPreserveEndpoints(_ name: String) throws {
    let root = try endpointRoot(name)
    let original = try #require((root["trains"] as? [[String: Any]])?.first)
    let start = original["sfz"] as? String ?? "", end = original["zdz"] as? String ?? ""
    let directory = try endpointDirectory("row-note-\(name)")
    let workspace = DiagramWorkspace(document: try endpointDecode(root))
    let train = workspace.document.trains[0]
    var updated = train.stops[0]
    updated.note = "只编辑停站备注"
    updated.departureSecond = 10
    workspace.updateStop(in: train.id, at: 0, to: updated)
    let saved = try endpointSave(workspace.session, to: directory.appendingPathComponent("edited.pyetgr"))
    try endpointAssert(endpointDecode(saved), start: start, end: end)
    workspace.undo()
    #expect(workspace.document.trains[0].stops[0].note.isEmpty)
    workspace.redo()
    #expect(workspace.document.trains[0].stops[0].note == "只编辑停站备注")
    try endpointAssert(workspace.document, start: start, end: end)
}

@Test @MainActor func close001ExplicitEndpointTransactionAndUndoRedo() throws {
    let workspace = DiagramWorkspace(document: try endpointDecode(endpointRoot("missing-both")))
    let directory = try endpointDirectory("explicit-transaction")
    let initial = workspace.session.currentStateID
    #expect(workspace.session.performTransaction(.init("明确设置始发终到")) { candidate in
        candidate.trains[0].origin = "自定始发"; candidate.trains[0].destination = "自定终到"
        return .changed
    })
    let edited = workspace.session.currentStateID
    let saved = try endpointSave(workspace.session, to: directory.appendingPathComponent("explicit.pyetgr"))
    try endpointAssert(endpointDecode(saved), start: "自定始发", end: "自定终到")
    workspace.undo()
    #expect(workspace.session.currentStateID == initial)
    try endpointAssert(workspace.document, start: "", end: "")
    workspace.redo()
    #expect(workspace.session.currentStateID == edited)
    try endpointAssert(workspace.document, start: "自定始发", end: "自定终到")
}

@Test @MainActor func close001ExplicitResetCommandStillDeclaresEndpointsAndUndoes() throws {
    let workspace = DiagramWorkspace(document: try endpointDecode(endpointRoot("missing-both")))
    workspace.resetAllTerminals()
    try endpointAssert(workspace.document, start: "甲", end: "丁")
    workspace.undo()
    try endpointAssert(workspace.document, start: "", end: "")
    workspace.redo()
    try endpointAssert(workspace.document, start: "甲", end: "丁")
}

@Test @MainActor func close001NewAndCopiedTrainIntentIsUnchanged() throws {
    let workspace = DiagramWorkspace(document: try endpointDecode(endpointRoot("missing-both")))
    workspace.selectedTrainID = workspace.document.trains[0].id
    workspace.duplicateSelectedTrain()
    #expect(workspace.selectedTrain?.origin == "" && workspace.selectedTrain?.destination == "")
    workspace.addTrain()
    #expect(workspace.selectedTrain?.origin == "甲" && workspace.selectedTrain?.destination == "丁")
    workspace.undo()
    #expect(workspace.document.trains.count == 2)
    workspace.redo()
    #expect(workspace.document.trains.last?.origin == "甲")
}

@Test @MainActor func close001SplitStillIntentionallyDefinesFragmentEndpoints() throws {
    let workspace = DiagramWorkspace(document: try endpointDecode(endpointRoot("missing-both")))
    workspace.selectedTrainID = workspace.document.trains[0].id
    #expect(workspace.splitSelectedTrain(after: 1))
    #expect(workspace.document.trains.map(\.origin) == ["甲", "丙"])
    #expect(workspace.document.trains.map(\.destination) == ["乙", "丁"])
    workspace.undo()
    #expect(workspace.document.trains.count == 1)
    try endpointAssert(workspace.document, start: "", end: "")
    workspace.redo()
    #expect(workspace.document.trains.map(\.destination) == ["乙", "丁"])
}

@Test(arguments: ["missing-both", "explicit-matching", "explicit-nonlocal"]) @MainActor
func close001StationRenameOnlyUpdatesDeclaredMatchingBoundary(_ name: String) throws {
    let workspace = DiagramWorkspace(document: try endpointDecode(endpointRoot(name)))
    let original = workspace.document.trains[0]
    var renamed = original.stops[0]; renamed.station = "改名甲"
    workspace.updateStop(in: original.id, at: 0, to: renamed)
    #expect(workspace.document.trains[0].origin == (name == "explicit-matching" ? "改名甲" : original.origin))
    #expect(workspace.document.trains[0].destination == original.destination)
    workspace.undo()
    #expect(workspace.document.trains[0].origin == original.origin)
}

private func endpointQt(_ url: URL) throws -> [String: Any] {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["QETRC_QT_ENDPOINT_PROBE"]))
    task.arguments = [url.path]
    let output = Pipe(); task.standardOutput = output
    try task.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    try #require(task.terminationStatus == 0)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_ENDPOINT_PROBE"] != nil), arguments: endpointCases) @MainActor
func close001ActualOfficialQtTrainAndTrackEventsRemainEquivalent(_ name: String) throws {
    let directory = try endpointDirectory("qt-\(name)")
    let root = try endpointRoot(name)
    let input = directory.appendingPathComponent("input.pyetgr")
    try endpointWrite(root, to: input)
    let workspace = DiagramWorkspace(document: try endpointDecode(root))
    let unchanged = directory.appendingPathComponent("no-edit.pyetgr")
    _ = try endpointSave(workspace.session, to: unchanged)
    workspace.session.performTransaction(.init("无关文档备注")) { candidate in
        candidate.note = "不设置始发终到"; return .changed
    }
    let edited = directory.appendingPathComponent("edited.pyetgr")
    _ = try endpointSave(workspace.session, to: edited)
    let reference = try endpointQt(input)
    for (label, file) in [("input", input), ("no-edit", unchanged), ("edited", edited)] {
        let actual = label == "input" ? reference : try endpointQt(file)
        #expect(NSArray(array: actual["trains"] as? [Any] ?? []).isEqual(to: reference["trains"] as? [Any] ?? []))
        #expect(NSArray(array: actual["stations"] as? [Any] ?? []).isEqual(to: reference["stations"] as? [Any] ?? []))
        let qtTrain = try #require((actual["trains"] as? [[String: Any]])?.first)
        let row = try #require((root["trains"] as? [[String: Any]])?.first)
        #expect(qtTrain["hasStartingTime"] as? Bool == ((row["sfz"] as? String ?? "") == "甲"))
        #expect(qtTrain["hasTerminalTime"] as? Bool == ((row["zdz"] as? String ?? "") == "丁"))
        try endpointWrite(actual, to: directory.appendingPathComponent(label + "-qt.json"))
    }
}
