import Foundation
import Testing
@testable import QETRCMac

private let closureFixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Fixtures/Compatibility/s1-closure.json")
private func closureJSON(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}
private func closureCases(_ kind: String) throws -> [[String: Any]] {
    try #require(closureJSON(Data(contentsOf: closureFixtureURL))[kind] as? [[String: Any]])
}
private func closureRoot() -> [String: Any] {
    ["line": ["name": "中文&兼容", "stations": []],
     "trains": [["checi": ["8801", "8801", ""], "type": "通勤", "passenger": 1, "timetable": []]],
     "extension_closure": ["keep": 0]]
}
private func closureQt(_ root: [String: Any]) throws -> [String: Any] {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"]))
    let input = Pipe(), output = Pipe()
    task.standardInput = input; task.standardOutput = output
    try task.run()
    try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: root))
    try input.fileHandleForWriting.close()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    try #require(task.terminationStatus == 0)
    return try closureJSON(bytes)
}
private func closureRecord(_ name: String, root: [String: Any]) throws {
    guard let path = ProcessInfo.processInfo.environment["QETRC_CLOSURE_EVIDENCE"] else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        .write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
}

@Test func closureBuiltinDefaultTypeIsEffectiveButNotMaterialized() throws {
    let root = closureRoot()
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "missing")
    #expect(document.trains[0].colorHex?.lowercased() == "#008000")
    #expect(document.trains[0].lineWidth == 1.5)
    #expect(document.typeRules.contains { $0.category == "通勤" })
    let saved = try closureJSON(QETRCFileEncoder.encode(document))
    #expect(saved["config"] == nil)
    #expect(((saved["trains"] as? [[String: Any]])?[0]["UI"] as? [String: Any])?.isEmpty == true)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
func closureTypeMatrixMatchesOfficialQtBeforeAndAfterSave() throws {
    for item in try closureCases("types") {
        for pen in ["missing", "empty", "explicit"] {
            var root = closureRoot()
            root.merge(item["root"] as! [String: Any]) { _, new in new }
            var trains = root["trains"] as! [[String: Any]]
            if pen == "empty" { trains[0]["UI"] = [:] as [String: Any] }
            if pen == "explicit" { trains[0]["UI"] = ["Color": "#abcdef"] }
            root["trains"] = trains
            let name = "type-\(item["name"]!)-\(pen)"
            let reference = try closureQt(root)
            var document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: name)
            let expected = (reference["trains"] as! [[String: Any]])[0]
            #expect(document.trains[0].category == expected["type"] as? String)
            #expect(document.trains[0].colorHex?.lowercased() == expected["color"] as? String)
            #expect(document.trains[0].lineWidth == expected["width"] as? Double)
            #expect(document.trains[0].lineStyle == expected["style"] as? Int)
            let unchanged = try closureJSON(QETRCFileEncoder.encode(document))
            #expect(NSDictionary(dictionary: unchanged["config"] as? [String: Any] ?? [:])
                .isEqual(to: root["config"] as? [String: Any] ?? [:]))
            document.trains[0].number = "兼容编辑-8801"
            let saved = try closureJSON(QETRCFileEncoder.encode(document))
            let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: saved), fallbackName: name)
            let afterQt = try closureQt(saved)
            #expect(NSArray(array: reference["trains"] as! [Any]).isEqual(to: afterQt["trains"] as! [Any]))
            #expect(reopened.trains[0].colorHex == document.trains[0].colorHex)
            #expect(reopened.trains[0].lineWidth == document.trains[0].lineWidth)
            try closureRecord(name, root: ["input": root, "qt": reference, "no_edit": unchanged, "edited": saved, "qt_reopened": afterQt])
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
func closurePageInheritanceAndPresenceMatchOfficialQt() throws {
    for item in try closureCases("pages") {
        var root = closureRoot()
        root["config"] = ["seconds_per_pix": 62.0, "start_hour": 3, "text_color": "#123456", "margins": ["left": 444], "transparent_config": false]
        var page = item["page"] as! [String: Any]
        page["name"] = "继承测试"; page["railways"] = ["中文&兼容"]
        root["pages"] = [page]
        let name = "page-\(item["name"]!)"
        let reference = try closureQt(root)
        let expected = (reference["pages"] as! [[String: Any]])[0]
        var document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: name)
        #expect(document.pages[0].secondsPerPixel == expected["seconds_per_pix"] as? Double)
        #expect(document.pages[0].startHour == expected["start_hour"] as? Int)
        #expect(document.pages[0].textColorHex.lowercased() == expected["text_color"] as? String)
        let unchanged = try closureJSON(QETRCFileEncoder.encode(document))
        let unchangedPage = (unchanged["pages"] as! [[String: Any]])[0]
        #expect(NSDictionary(dictionary: unchangedPage["config"] as? [String: Any] ?? [:]).isEqual(to: page["config"] as? [String: Any] ?? [:]))
        #expect((unchangedPage["config"] == nil) == (page["config"] == nil))
        document.pages[0].secondsPerPixel = 17
        let edited = try closureJSON(QETRCFileEncoder.encode(document))
        let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: edited), fallbackName: name)
        let after = (try closureQt(edited)["pages"] as! [[String: Any]])[0]
        #expect(reopened.pages[0].secondsPerPixel == 17)
        #expect(after["seconds_per_pix"] as? Double == 17)
        #expect(after["start_hour"] as? Int == expected["start_hour"] as? Int)
        #expect(after["text_color"] as? String == expected["text_color"] as? String)
        try closureRecord(name, root: ["input": root, "qt": reference, "no_edit": unchanged, "edited": edited, "qt_reopened": after])
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
func closureAllBuiltinTypesAndRulesMatchFrozenQt() throws {
    let root = closureRoot()
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "all defaults")
    let reference = try closureQt(root)
    let rules = (reference["type_config"] as! [String: Any])["type_regex"] as! [[Any]]
    #expect(document.typeRules.count == rules.count)
    for (actual, expected) in zip(document.typeRules, rules) {
        #expect(actual.category == expected[0] as? String)
        #expect(actual.pattern == expected[1] as? String)
        #expect(actual.passenger == expected[2] as? Bool)
    }
    for (name, fields) in reference["styles"] as! [String: [Any]] {
        #expect(document.typeStyles[name]?.colorHex.lowercased() == fields[0] as? String)
        #expect(document.typeStyles[name]?.lineStyle == fields[1] as? Int)
        #expect(document.typeStyles[name]?.lineWidth == fields[2] as? Double)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
func closureUnknownExplicitTypeDoesNotUseConfiguredDefaultType() throws {
    var root = closureRoot()
    root["config"] = ["default_colors": ["default": "#abcdef"], "line_styles": ["default": [3, 1.2]]]
    root["trains"] = ["其他", "其他_"].map { ["checi": [$0], "type": $0, "timetable": []] as [String: Any] }
    let reference = try closureQt(root)
    let expected = reference["trains"] as! [[String: Any]]
    let document = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "unknown")
    for index in document.trains.indices {
        #expect(document.trains[index].colorHex?.lowercased() == expected[index]["color"] as? String)
        #expect(document.trains[index].lineStyle == expected[index]["style"] as? Int)
        #expect(document.trains[index].lineWidth == expected[index]["width"] as? Double)
    }
    let saved = try closureJSON(QETRCFileEncoder.encode(document))
    #expect(NSArray(array: expected).isEqual(to: try closureQt(saved)["trains"] as! [Any]))
    try closureRecord("unknown-vs-default", root: ["input": root, "qt": reference, "saved": saved])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
@MainActor func closureTypeConfigurationEditSurvivesFallbackAndUndo() throws {
    for item in try closureCases("types") {
        var root = closureRoot()
        root.merge(item["root"] as! [String: Any]) { _, new in new }
        let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "edit"))
        workspace.updateTypeStyle(named: "通勤", colorHex: "#abcdef")
        let encoded = try QETRCFileEncoder.encode(workspace.document)
        let saved = try closureJSON(encoded)
        let reopened = try QETRCFileDecoder.decode(encoded, fallbackName: "reopen")
        let qt = (try closureQt(saved)["trains"] as! [[String: Any]])[0]
        #expect(reopened.trains[0].colorHex?.lowercased() == "#abcdef")
        #expect(qt["color"] as? String == "#abcdef")
        #expect((saved["trains"] as! [[String: Any]])[0]["UI"] as? [String: String] == [:])
        workspace.undo()
        let undone = try closureJSON(QETRCFileEncoder.encode(workspace.document))
        #expect(NSDictionary(dictionary: undone["config"] as? [String: Any] ?? [:]).isEqual(to: root["config"] as? [String: Any] ?? [:]))
        try closureRecord("type-config-edit-\(item["name"]!)", root: ["input": root, "edited": saved, "qt": qt, "undone": undone])
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
@MainActor func closureRootTransparencyPageEditAndUndoKeepSemantics() throws {
    for flag in [true, false] {
        var root = closureRoot()
        root["config"] = ["transparent_config": flag, "seconds_per_pix": 62, "text_color": "#123456"]
        root["pages"] = [["name": "继承", "config": ["transparent_config": true, "rail_font": "ignored-font", "extension_page": "keep"]]]
        let reference = (try closureQt(root)["pages"] as! [[String: Any]])[0]
        let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "root"))
        #expect(workspace.activePage.secondsPerPixel == reference["seconds_per_pix"] as? Double)
        workspace.updateActivePage(secondsPerPixel: 17)
        let edited = try closureJSON(QETRCFileEncoder.encode(workspace.document))
        let after = (try closureQt(edited)["pages"] as! [[String: Any]])[0]
        #expect(after["seconds_per_pix"] as? Double == 17)
        #expect(after["rail_font"] as? String == reference["rail_font"] as? String)
        #expect(after["text_color"] as? String == reference["text_color"] as? String)
        #expect(((edited["pages"] as! [[String: Any]])[0]["config"] as! [String: Any])["extension_page"] as? String == "keep")
        workspace.undo()
        let undone = try closureJSON(QETRCFileEncoder.encode(workspace.document))
        #expect(NSDictionary(dictionary: (undone["pages"] as! [[String: Any]])[0]).isEqual(to: (root["pages"] as! [[String: Any]])[0].merging(["railways": ["中文&兼容"], "note": ""]) { _, new in new }))
        try closureRecord("root-transparent-\(flag)", root: ["input": root, "edited": edited, "qt": after, "undone": undone])
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
@MainActor func closureDefaultTypeAliasEditMatchesQtInMemoryAndOnDisk() throws {
    for name in ["default", "其他_"] {
        var root = closureRoot()
        root["trains"] = [["checi": ["空缺省类型"], "type": "其他_", "timetable": []]]
        let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: "aliases"))
        workspace.updateTypeStyle(named: name, colorHex: "#abcdef", lineWidth: 2.25)
        #expect(workspace.document.typeStyles["default"] == workspace.document.typeStyles["其他_"])
        #expect(workspace.document.typeStyles["其他_"]?.colorHex == "#abcdef")
        let saved = try closureJSON(QETRCFileEncoder.encode(workspace.document))
        let qt = (try closureQt(saved)["trains"] as! [[String: Any]])[0]
        #expect(qt["color"] as? String == "#abcdef")
        #expect(qt["width"] as? Double == 2.25)
        workspace.undo()
        #expect(workspace.document.typeStyles["default"] == workspace.document.typeStyles["其他_"])
        #expect(workspace.document.typeStyles["其他_"]?.colorHex == "#008000")
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_SEMANTICS_PROBE"] != nil))
@MainActor func closureRealSaveServiceWritesAndReopensCompatibleFiles() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-closure-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    for item in try closureCases("pages") {
        let name = "disk-\(item["name"]!)"
        var root = closureRoot()
        root["config"] = ["seconds_per_pix": 62, "text_color": "#123456"]
        var page = item["page"] as! [String: Any]
        page["name"] = "磁盘继承"
        root["pages"] = [page]
        let workspace = DiagramWorkspace(document: try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: root), fallbackName: name))
        let target = directory.appendingPathComponent(name + ".pyetgr")
        var outcome: Result<DocumentSaveResult, Error>?
        workspace.session.saveService.save(to: target) { outcome = $0 }
        _ = try #require(outcome).get()
        let noEditBytes = try Data(contentsOf: target)
        let noEdit = try closureJSON(noEditBytes)
        #expect(NSDictionary(dictionary: (noEdit["pages"] as! [[String: Any]])[0]["config"] as? [String: Any] ?? [:])
            .isEqual(to: page["config"] as? [String: Any] ?? [:]))
        workspace.updateActivePage(secondsPerPixel: 17)
        workspace.updateTypeStyle(named: "通勤", colorHex: "#abcdef")
        workspace.session.saveService.save(to: target) { outcome = $0 }
        _ = try #require(outcome).get()
        #expect(!workspace.isDirty && workspace.session.canUndo)
        let editedBytes = try Data(contentsOf: target)
        let edited = try closureJSON(editedBytes)
        let reopened = try QETRCFileDecoder.decode(editedBytes, fallbackName: name)
        let qt = try closureQt(edited)
        #expect(reopened.pages[0].secondsPerPixel == 17)
        #expect(reopened.trains[0].colorHex == "#abcdef")
        #expect((qt["pages"] as! [[String: Any]])[0]["seconds_per_pix"] as? Double == 17)
        #expect((qt["trains"] as! [[String: Any]])[0]["color"] as? String == "#abcdef")
        if let path = ProcessInfo.processInfo.environment["QETRC_CLOSURE_EVIDENCE"] {
            let evidence = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
            try noEditBytes.write(to: evidence.appendingPathComponent(name + "-no-edit.pyetgr"), options: .atomic)
            try editedBytes.write(to: evidence.appendingPathComponent(name + "-edited.pyetgr"), options: .atomic)
        }
        try closureRecord(name, root: ["input": root, "no_edit": noEdit, "edited": edited, "qt": qt])
    }
}
