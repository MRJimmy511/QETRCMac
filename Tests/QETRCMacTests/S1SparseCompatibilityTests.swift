import Foundation
import Testing
@testable import QETRCMac

private let sparseNames = ["missing", "empty", "rules-only", "color-only", "line-only", "explicit-zero", "global-inheritance", "transparent"]

private func sparseObject(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func sparseRoot(_ name: String) throws -> [String: Any] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Compatibility/qt-sparse-type-configs.json")
    let cases = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    let config = try #require(cases.first { $0["name"] as? String == name }?["config"] as? [String: Any])
    return ["line": ["name": "稀疏测试", "stations": []], "config": config,
            "trains": [["checi": ["G1", "", ""], "type": "客运测试", "passenger": 1, "UI": [:], "timetable": []]],
            "extension_root": ["keep": true]]
}

@Test(arguments: sparseNames)
func sparseNoEditPreservesPresenceAndValues(_ name: String) throws {
    let original = try sparseRoot(name)
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: original), fallbackName: name)
    let saved = try sparseObject(QETRCFileEncoder.encode(document))
    #expect(NSDictionary(dictionary: saved["config"] as! [String: Any]).isEqual(to: original["config"] as! [String: Any]))
    #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
    #expect(((saved["trains"] as! [[String: Any]])[0]["UI"] as? [String: Any])?.isEmpty == true)
}

@Test func sparseNoConfigStaysAbsent() throws {
    let document = try QETRCFileDecoder.decode(Data(#"{"line":{"name":"空","stations":[]}}"#.utf8), fallbackName: "空")
    let saved = try sparseObject(QETRCFileEncoder.encode(document))
    #expect(saved["config"] == nil)
}

@Test func sparseLocalDefaultWidthsAreResolvedWithoutBecomingOverrides() throws {
    let root = try sparseRoot("rules-only")
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "widths")
    #expect(document.typeStyles["客运测试"]?.lineWidth == 2.75)
    #expect(document.typeStyles["货运测试"]?.lineWidth == 0.75)
    #expect(document.typeStyles["客运测试"]?.colorHex == "#008000")
    let saved = try sparseObject(QETRCFileEncoder.encode(document))
    #expect((saved["config"] as? [String: Any])?["line_styles"] == nil)
}

@Test @MainActor func sparsePartialTrainPenDoesNotFreezeUnspecifiedMembers() throws {
    var root = try sparseRoot("color-only")
    var trains = root["trains"] as! [[String: Any]]
    trains[0]["UI"] = ["Color": "#fedcba", "extension_pen": "keep"]
    root["trains"] = trains
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "partial pen"))
    workspace.updateTypeStyle(named: "客运测试", lineWidth: 3.75)
    let saved = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    let pen = (saved["trains"] as! [[String: Any]])[0]["UI"] as! [String: Any]
    #expect(pen["Color"] as? String == "#fedcba")
    #expect(pen["extension_pen"] as? String == "keep")
    #expect(pen["LineWidth"] == nil)
    #expect(pen["LineStyle"] == nil)
    let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: saved), fallbackName: "partial pen")
    #expect(reopened.trains[0].lineWidth == 3.75)
}

@Test @MainActor func sparseIndividualPenEditStillSavesExplicitWidth() throws {
    let root = try sparseRoot("color-only")
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "individual"))
    workspace.updateTrainPresentation(id: workspace.document.trains[0].id, lineWidth: 5)
    let saved = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    #expect(((saved["trains"] as! [[String: Any]])[0]["UI"] as? [String: Any])?["LineWidth"] as? Double == 5)
}

@Test @MainActor func sparseExplicitTrainZeroWidthStillInheritsAfterTypeEdit() throws {
    var root = try sparseRoot("color-only")
    var trains = root["trains"] as! [[String: Any]]
    trains[0]["UI"] = ["Color": "#fedcba", "LineWidth": 0, "LineStyle": 0]
    root["trains"] = trains
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "zero pen"))
    #expect(workspace.document.trains[0].lineWidth == 2.75)
    workspace.updateTypeStyle(named: "客运测试", lineWidth: 4.5)
    let data = try QETRCFileEncoder.encode(workspace.document)
    let saved = try sparseObject(data)
    let pen = (saved["trains"] as! [[String: Any]])[0]["UI"] as! [String: Any]
    #expect(pen["LineWidth"] as? Double == 0)
    #expect(pen["LineStyle"] as? Int == 0)
    let reopened = try QETRCFileDecoder.decode(data, fallbackName: "zero pen")
    #expect(reopened.trains[0].lineWidth == 4.5)
    #expect(reopened.trains[0].lineStyle == 0)
    #expect(reopened.trains[0].colorHex == "#fedcba")
}

@Test @MainActor func sparseColorEditDoesNotFreezeInheritedWidthOrTrainPen() throws {
    let root = try sparseRoot("color-only")
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "edit"))
    workspace.updateTypeStyle(named: "客运测试", colorHex: "#abcdef")
    let saved = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    let config = saved["config"] as! [String: Any]
    #expect(config["line_styles"] == nil)
    #expect((config["default_colors"] as? [String: String])?["客运测试"] == "#abcdef")
    #expect(((saved["trains"] as! [[String: Any]])[0]["UI"] as? [String: Any])?.isEmpty == true)
    let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: saved), fallbackName: "edit")
    #expect(reopened.trains[0].colorHex == "#abcdef")
    workspace.undo()
    let undone = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    #expect(NSDictionary(dictionary: undone["config"] as! [String: Any]).isEqual(to: root["config"] as! [String: Any]))
}

@Test @MainActor func sparseWidthEditDoesNotInventColor() throws {
    let root = try sparseRoot("line-only")
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "edit"))
    workspace.updateTypeStyle(named: "客运测试", lineWidth: 0)
    let saved = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    let config = saved["config"] as! [String: Any]
    #expect(config["default_colors"] == nil)
    #expect(((config["line_styles"] as? [String: [Double]])?["客运测试"]) == [2, 0])
}

@Test func sparseMalformedMembersAreNotSilentlyReplaced() throws {
    let invalid: [[String: Any]] = [
        ["type_regex": [["类型"]]], ["type_regex": [["类型", "^X", "true"]]],
        ["default_colors": ["类型": 42]], ["line_styles": ["类型": "bad"]],
        ["line_styles": ["类型": [1]]], ["line_styles": ["类型": [true, 1]]],
        ["line_styles": ["类型": [1, -2]]], ["line_styles": ["类型": [1.5, 2]]],
        ["default_keche_width": "bad"]
    ]
    for config in invalid {
        let data = try JSONSerialization.data(withJSONObject: ["config": config])
        #expect(throws: QETRCTypeConfigCompatibility.Error.self) {
            try QETRCFileDecoder.decode(data, fallbackName: "invalid")
        }
    }
}

private func sparseQt(_ root: [String: Any], defaults: [String: Any]? = nil) throws -> [String: Any] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"]))
    if let defaults { process.arguments = [String(decoding: try JSONSerialization.data(withJSONObject: defaults), as: UTF8.self)] }
    let input = Pipe(), output = Pipe()
    process.standardInput = input; process.standardOutput = output
    try process.run()
    try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: root))
    try input.fileHandleForWriting.close()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
    return try sparseObject(result)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"] != nil), arguments: sparseNames)
func sparseRawQtConfigDirectlyThroughSwift(_ name: String) throws {
    let root = try sparseRoot(name)
    // Deliberately decode the RAW input, never the Qt-normalized output.
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: name)
    let saved = try sparseObject(QETRCFileEncoder.encode(document))
    let before = try sparseQt(root)
    let after = try sparseQt(saved)
    #expect(NSDictionary(dictionary: before["resolved_styles"] as! [String: Any]).isEqual(to: after["resolved_styles"] as! [String: Any]))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"] != nil))
func sparsePreservesIndependentGlobalDefaults() throws {
    let root = try sparseRoot("global-inheritance")
    let defaults: [String: Any] = ["type_regex": [["客运测试", "^G", true]], "default_keche_width": 4.25,
                                   "default_colors": ["客运测试": "#abcdef"], "line_styles": ["客运测试": [3, 4.25]]]
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "global")
    let saved = try sparseObject(QETRCFileEncoder.encode(document))
    let before = try sparseQt(root, defaults: defaults)
    let after = try sparseQt(saved, defaults: defaults)
    #expect(NSDictionary(dictionary: before["resolved_styles"] as! [String: Any]).isEqual(to: after["resolved_styles"] as! [String: Any]))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"] != nil))
@MainActor func sparseEditedRawConfigKeepsQtInheritedWidth() throws {
    let root = try sparseRoot("color-only")
    let before = try sparseQt(root)["resolved_styles"] as! [String: Any]
    let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "edit"))
    workspace.updateTypeStyle(named: "客运测试", colorHex: "#abcdef")
    let saved = try sparseObject(QETRCFileEncoder.encode(workspace.document))
    let after = try sparseQt(saved)["resolved_styles"] as! [String: Any]
    let old = before["客运测试"] as! [Any], new = after["客运测试"] as! [Any]
    #expect(new[0] as? String == "#abcdef")
    #expect(new[1] as? Int == old[1] as? Int)
    #expect(new[2] as? Double == old[2] as? Double)
    #expect(new[2] as? Double == 2.75)
}
