import Foundation
import Testing
@testable import QETRCMac

private func s4RuntimeOrderDocument() -> DiagramDocument {
    let railway = Railway(name: "运行期顺序线", stations: ["甲", "乙", "丙", "丁"].enumerated().map {
        Station(name: $0.element, kilometer: Double($0.offset * 10), direction: 3)
    })
    let train = Train(number: "S4-ORDER", category: "", origin: "", destination: "", color: .blue,
                      stops: railway.stations.enumerated().map {
                          TimetableStop(station: $0.element.name, arrival: 480 + $0.offset * 10, departure: 480 + $0.offset * 10)
                      })
    return DiagramDocument(title: "运行期分配顺序", railways: [railway],
        pages: [DiagramPage(name: "页", railwayNames: [railway.name])], trains: [train], paths: [
            TrainPath(name: "P1", note: "", startStation: "甲", segments: [
                .init(railwayName: railway.name, endStation: "乙", direction: 0)], trainNumbers: [], valid: true),
            TrainPath(name: "P2", note: "", startStation: "乙", segments: [
                .init(railwayName: railway.name, endStation: "丁", direction: 0)], trainNumbers: [], valid: true)
        ])
}

private func s4RuntimeQt(_ request: [String: Any], label: String) throws -> [String: Any] {
    let probe = try #require(ProcessInfo.processInfo.environment["QETRC_QT_BINDING_PROBE"])
    let bytes = try JSONSerialization.data(withJSONObject: request)
    let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
    process.executableURL = URL(fileURLWithPath: probe)
    process.standardInput = input; process.standardOutput = output; process.standardError = errors
    try process.run()
    input.fileHandleForWriting.write(bytes)
    try input.fileHandleForWriting.close()
    let stdout = output.fileHandleForReading.readDataToEndOfFile()
    let stderr = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if let directory = ProcessInfo.processInfo.environment["QETRC_S4_BINDING_EVIDENCE"] {
        let target = URL(fileURLWithPath: directory).appendingPathComponent(label + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for (name, data) in [("input.json", bytes), ("qt-output.json", stdout), ("qt-stderr.log", stderr),
                             ("exit-code.txt", Data("\(process.terminationStatus)\n".utf8))] {
            try data.write(to: target.appendingPathComponent(name), options: .withoutOverwriting)
        }
    }
    try #require(process.terminationStatus == 0, "\(label): actual Qt data API failed: \(String(decoding: stderr, as: UTF8.self))")
    return try #require(JSONSerialization.jsonObject(with: stdout) as? [String: Any])
}

private func s4QtAssignedOrder(_ output: [String: Any]) throws -> [Int] {
    let train = try #require((output["trains"] as? [[String: Any]])?.first)
    return try #require(train["assigned_paths"] as? [Int])
}

private func s4QtOrderedRecords(_ output: [String: Any]) throws -> [[Int]] {
    let train = try #require((output["trains"] as? [[String: Any]])?.first)
    let adapters = try #require(train["adapters"] as? [[String: Any]])
    return try adapters.flatMap { adapter in
        try (try #require(adapter["lines"] as? [[String: Any]])).map { line in
            try (try #require(line["stations"] as? [[String: Any]])).map {
                try #require($0["timetable_index"] as? Int)
            }
        }
    }
}

/// Qt TrainPath::addTrain appends Train::paths. JSON has no per-train path
/// ordering field, so reloading canonically restores document path order.
/// This compares real Qt data API mutations, not actual native GUI commands.
@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_BINDING_PROBE"] != nil),
      arguments: [[1, 0], [0, 1]])
@MainActor func s4QtActualRuntimeAssignmentOrderAndCanonicalReopen(_ order: [Int]) throws {
    let initial = try QETRCFileEncoder.encode(s4RuntimeOrderDocument())
    let root = try JSONSerialization.jsonObject(with: initial)
    let qt = try s4RuntimeQt(["document": root, "assign_path_order": order, "train_index": 0],
                             label: "runtime-assign-\(order)")
    #expect(try s4QtAssignedOrder(qt) == order)
    let document = try QETRCFileDecoder.decode(initial, fallbackName: "runtime")
    let workspace = DiagramWorkspace(document: document)
    let id = try #require(workspace.document.trains.first?.id)
    for path in order { workspace.toggleTrain(id: id, inPathAt: path) }
    func assigned(_ document: DiagramDocument, _ graph: DocumentBindingResult, _ trainID: UUID) throws -> [Int] {
        try #require(graph.trains[trainID]).assignedPathIDs.map { pathID in
            try #require(document.paths.firstIndex { $0.id == pathID })
        }
    }
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == s4QtAssignedOrder(qt))
    let runs = try #require(workspace.bindingResult.trains[id]).runs.map { $0.stops.map(\.timetableIndex) }
    #expect(try runs == s4QtOrderedRecords(qt))
    workspace.undo()
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == [order[0]])
    workspace.redo()
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == order)
    let reassignedQt = try s4RuntimeQt(["document": root, "assign_path_order": order,
        "remove_path_order": [order[0]], "reassign_path_order": [order[0]]], label: "runtime-reassign-\(order)")
    workspace.toggleTrain(id: id, inPathAt: order[0])
    workspace.toggleTrain(id: id, inPathAt: order[0])
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == s4QtAssignedOrder(reassignedQt))
    #expect(try s4QtAssignedOrder(reassignedQt) == [order[1], order[0]])
    workspace.undo(); workspace.undo()
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == order)
    let removedQt = try s4RuntimeQt(["document": root, "assign_path_order": order,
        "remove_path_order": order], label: "runtime-remove-all-\(order)")
    for path in order { workspace.toggleTrain(id: id, inPathAt: path) }
    #expect(try s4QtAssignedOrder(removedQt).isEmpty)
    #expect(try assigned(workspace.document, workspace.bindingResult, id).isEmpty)
    let automaticRuns = try #require(workspace.bindingResult.trains[id]).runs.map { $0.stops.map(\.timetableIndex) }
    #expect(try automaticRuns == s4QtOrderedRecords(removedQt))
    workspace.undo(); workspace.undo()
    #expect(try assigned(workspace.document, workspace.bindingResult, id) == order)
    let swiftSaved = try QETRCFileEncoder.encode(workspace.document)
    let swiftSavedRoot = try #require(JSONSerialization.jsonObject(with: swiftSaved) as? [String: Any])
    for path in try #require(swiftSavedRoot["paths"] as? [[String: Any]]) {
        #expect(path["pathOrder"] == nil && path["path_order"] == nil && path["trainReferences"] == nil)
    }
    // Reopen both actual saves. [1,0] is intentionally normalized to [0,1]
    // by the official wire format; do not claim runtime order is persisted.
    let qtReopened = try s4RuntimeQt(["document": try #require(qt["saved"] as? [String: Any])],
                                     label: "runtime-reopen-\(order)")
    let reopened = try QETRCFileDecoder.decode(swiftSaved, fallbackName: "reopened")
    let reopenedID = try #require(reopened.trains.first?.id)
    #expect(try s4QtAssignedOrder(qtReopened) == [0, 1])
    #expect(try assigned(reopened, TrainRailwayBinding.bind(document: reopened), reopenedID) == s4QtAssignedOrder(qtReopened))
}
