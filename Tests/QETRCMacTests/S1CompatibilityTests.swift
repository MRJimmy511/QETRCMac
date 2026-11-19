import Foundation
import Testing
@testable import QETRCMac

private func compatibilityFixture() throws -> Data {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: tests.appendingPathComponent("Fixtures/Compatibility/qt-type-config.pyetgr"))
}

private func jsonObject(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Test func s1PassengerEnumLabelsAndRawValuesMatchQt() throws {
    #expect(TrainPassenger.allCases.map(\.rawValue) == [0, 1, 2])
    #expect(TrainPassenger.allCases.map(\.title) == ["货运", "自动（按列车类型）", "客运"])
    let result = try QETRCFileDecoder.decodeWithDiagnostics(compatibilityFixture(), fallbackName: "passenger")
    #expect(result.document.trains.map(\.passengerMode) == [.automatic, .freight, .passenger])
    let saved = try jsonObject(QETRCFileEncoder.encode(result.document))
    #expect((saved["trains"] as? [[String: Any]])?.compactMap { $0["passenger"] as? Int } == [1, 0, 2])
}

@Test func s1MissingPassengerDefaultsToAutoAndUnknownIntegerSurvives() throws {
    let data = Data(#"{"trains":[{"checi":["A"]},{"checi":["B"],"passenger":9}]}"#.utf8)
    let result = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: "passenger")
    #expect(result.document.trains[0].passengerMode == .automatic)
    #expect(result.document.trains[1].passengerMode == nil)
    #expect(result.document.trains[1].passenger == 9)
    #expect(result.diagnostics.map(\.code) == [.unknownPassenger])
    #expect(result.diagnostics[0].path == "$.trains[1].passenger")
    let saved = try jsonObject(QETRCFileEncoder.encode(result.document))
    #expect((saved["trains"] as? [[String: Any]])?[1]["passenger"] as? Int == 9)
    #expect(saved["diagnostics"] == nil)
}

@Test func s1ReportsExistingLossyImportFallbacksWithoutChangingTimeRules() throws {
    let data = Data(#"{"trains":[{"checi":[]},{"checi":["A"],"timetable":[{}, {"zhanming":"甲","ddsj":"bad","cfsj":"bad"}]}]}"#.utf8)
    let result = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: "diagnostics")
    #expect(result.diagnostics.map(\.code) == [.skippedTrain, .skippedTimetableStop, .defaultedTime, .defaultedTime])
    #expect(result.diagnostics.map(\.path) == ["$.trains[0].checi", "$.trains[1].timetable[0].zhanming", "$.trains[1].timetable[1].ddsj", "$.trains[1].timetable[1].cfsj"])
    #expect(result.document.trains.count == 1)
    // S3 supersedes the old lossy midnight fallback. Invalid is not unknown.
    #expect(result.document.trains[0].stops[0].arrivalTime.status == .invalid)
    #expect(result.document.trains[0].stops[0].departureTime.status == .invalid)
    #expect(result.document.trains[0].stops[0].arrivalTime.clock == nil)
    #expect(result.document.trains[0].stops[0].departureTime.clock == nil)
}

@Test func s1ReadsStandardQtTypeConfigAndPreservesExtensions() throws {
    let result = try QETRCFileDecoder.decodeWithDiagnostics(compatibilityFixture(), fallbackName: "fixture")
    #expect(result.diagnostics.isEmpty)
    #expect(result.document.typeRules.map(\.category) == ["客运测试", "货运测试"])
    #expect(result.document.typeRules.map(\.passenger) == [true, false])
    #expect(result.document.trains[0].colorHex == "#123456")
    #expect(result.document.trains[0].lineWidth == 2.5)
    let source = try jsonObject(compatibilityFixture())
    let saved = try jsonObject(QETRCFileEncoder.encode(result.document))
    let config = try #require(saved["config"] as? [String: Any])
    let original = try #require(source["config"] as? [String: Any])
    for key in QETRCTypeConfigCompatibility.keys {
        #expect(saved[key] == nil)
        #expect(NSDictionary(dictionary: [key: config[key]!]).isEqual(to: [key: original[key]!]))
    }
    #expect(NSDictionary(dictionary: config["extension_config"] as! [String: Any])
        .isEqual(to: original["extension_config"] as! [String: Any]))
    #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
    #expect(config["seconds_per_pix"] as? Int == 25)
}

@Test func s1MigratesLegacyRootConfigWithoutLosingOtherFields() throws {
    var root = try jsonObject(compatibilityFixture())
    var config = root["config"] as! [String: Any]
    for key in QETRCTypeConfigCompatibility.keys { root[key] = config.removeValue(forKey: key) }
    root["config"] = config
    let result = try QETRCFileDecoder.decodeWithDiagnostics(JSONSerialization.data(withJSONObject: root), fallbackName: "legacy")
    #expect(result.diagnostics.filter { $0.code == .legacyTypeConfig }.count == 3)
    let saved = try jsonObject(QETRCFileEncoder.encode(result.document))
    #expect(QETRCTypeConfigCompatibility.keys.allSatisfy { saved[$0] == nil })
    let reopened = try QETRCFileDecoder.decodeWithDiagnostics(JSONSerialization.data(withJSONObject: saved), fallbackName: "saved")
    #expect(reopened.diagnostics.isEmpty)
    #expect(reopened.document.typeStyles == result.document.typeStyles)
    #expect((saved["extension_root"] as? [String: Bool])?["keep"] == true)
}

@Test func s1StandardEmptyConfigWinsOverConflictingLegacyFields() throws {
    let data = Data(##"{"config":{"type_regex":[],"default_colors":{},"line_styles":{}},"type_regex":[["旧","^X",true]],"default_colors":{"旧":"#123456"},"line_styles":{"旧":[2,1]}}"##.utf8)
    let result = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: "conflict")
    // Official TypeManager rejects a table containing only its default type:
    // the effective table falls back, while the explicit empty source remains.
    #expect(result.document.typeRules == QETRCTypeConfigCompatibility.builtinRules)
    #expect(!result.document.typeRules.contains { $0.category == "旧" })
    #expect(result.document.typeStyles["旧"] == nil)
    #expect(result.document.typeStyles["default"] == TrainTypeStyle(colorHex: "#008000", lineStyle: 1, lineWidth: 1))
    let saved = try jsonObject(QETRCFileEncoder.encode(result.document))
    #expect(NSDictionary(dictionary: saved["config"] as! [String: Any]).isEqual(to: ["type_regex": [], "default_colors": [:], "line_styles": [:]]))
    #expect(result.diagnostics.filter { $0.code == .conflictingTypeConfig }.count == 3)
}

@Test func s1FallsBackPerFieldOnlyWhenAbsent() throws {
    let data = Data(##"{"config":{"type_regex":[]},"default_colors":{"旧":"#123456"},"line_styles":{"旧":[0,0]}}"##.utf8)
    let result = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: "partial")
    #expect(result.document.typeRules.isEmpty)
    #expect(result.document.typeStyles["旧"]?.lineStyle == 0)
    #expect(result.document.typeStyles["旧"]?.lineWidth == 0)
    #expect(result.diagnostics.filter { $0.code == .legacyTypeConfig }.count == 2)
}

@Test func s1RejectsMalformedTypeConfigInsteadOfOverwritingIt() {
    for json in [#"{"config":null}"#, #"{"config":{"type_regex":42},"type_regex":[]}"#,
                 #"{"config":{"default_colors":[]}}"#, #"{"line_styles":"bad"}"#] {
        #expect(throws: QETRCTypeConfigCompatibility.Error.self) {
            try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "invalid")
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"] != nil,
               "未配置 Qt 类型探针；此项不是已通过的跨端验收"))
func s1ActualQtTypeManagerRoundTrip() throws {
    let path = try #require(ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"])
    func qt(_ data: Data) throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: data)
        try input.fileHandleForWriting.close()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        return try jsonObject(result)
    }
    // First normalize the fixture with the actual Qt writer, not Swift itself.
    let original = try qt(compatibilityFixture())
    #expect(original["passenger_values"] as? [Int] == [0, 1, 2])
    let qtDocument = try #require(original["document"] as? [String: Any])
    var swiftDocument = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: qtDocument), fallbackName: "Qt")
    #expect(swiftDocument.typeRules.map(\.category) == ["客运测试", "货运测试"])
    swiftDocument.typeRules[0].pattern = "^D"
    swiftDocument.typeRules[0].passenger = false
    swiftDocument.typeStyles["客运测试"] = .init(colorHex: "#abcdef", lineStyle: 4, lineWidth: 3.25)
    let saved = try QETRCFileEncoder.encode(swiftDocument)
    let returned = try qt(saved)
    let returnedDocument = try #require(returned["document"] as? [String: Any])
    let qtConfig = try #require(returnedDocument["config"] as? [String: Any])
    let swiftConfig = try #require(jsonObject(saved)["config"] as? [String: Any])
    for key in QETRCTypeConfigCompatibility.keys {
        #expect(NSDictionary(dictionary: [key: qtConfig[key]!]).isEqual(to: [key: swiftConfig[key]!]))
    }
    let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: returnedDocument), fallbackName: "Qt saved")
    #expect(reopened.typeRules[0].pattern == "^D")
    #expect(reopened.typeRules[0].passenger == false)
    #expect(reopened.typeStyles["客运测试"] == swiftDocument.typeStyles["客运测试"])
    #expect(reopened.trains.map(\.passenger) == [1, 0, 2])
    #expect((returnedDocument["extension_root"] as? [String: Bool])?["keep"] == true)
    #expect(qtConfig["extension_config"] is [String: Any])
}
