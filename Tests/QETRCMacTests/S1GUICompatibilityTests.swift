import Foundation
import Testing
@testable import QETRCMac

private let s1GUICases = ["empty", "single", "multiple", "midnight", "unicode", "duplicate", "custom", "extended", "upstream-sample"]

private func s1GUIObject(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func s1GUIFixture(_ name: String) throws -> Data {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: tests.appendingPathComponent("Fixtures/Compatibility/S1GUI/\(name).pyetgr"))
}

// These are codec/probe checks, NOT actual GUI round-trip acceptance.
@Test(arguments: s1GUICases)
func s1GUIFixtureCodecRoundTrip(_ name: String) throws {
    let input = try s1GUIFixture(name)
    let source = try s1GUIObject(input)
    let decoded = try QETRCFileDecoder.decodeWithDiagnostics(input, fallbackName: name)
    #expect(decoded.diagnostics.isEmpty)
    let data = try QETRCFileEncoder.encode(decoded.document)
    let saved = try s1GUIObject(data)
    let reopened = try QETRCFileDecoder.decodeWithDiagnostics(data, fallbackName: name)
    #expect(reopened.diagnostics.isEmpty)
    let second = try s1GUIObject(QETRCFileEncoder.encode(reopened.document))
    #expect(NSDictionary(dictionary: saved).isEqual(to: second))
    let originalTrains = source["trains"] as? [[String: Any]] ?? []
    let savedTrains = try #require(saved["trains"] as? [[String: Any]])
    #expect(savedTrains.count == originalTrains.count)
    for (before, after) in zip(originalTrains, savedTrains) {
        for key in ["checi", "passenger", "sfz", "zdz", "type", "UI", "s1gui_train_extension"] where before[key] != nil {
            #expect(NSDictionary(dictionary: [key: before[key]!]).isEqual(to: [key: after[key] as Any]), "\(name): trains.\(key)")
        }
        let oldStops = before["timetable"] as? [[String: Any]] ?? []
        let newStops = after["timetable"] as? [[String: Any]] ?? []
        #expect(oldStops.count == newStops.count)
        for (oldStop, newStop) in zip(oldStops, newStops) {
            // Qt TrainStation::fromJson defaults business to false; toJson omits false.
            var normalized = oldStop
            if normalized["business"] as? Bool == false { normalized.removeValue(forKey: "business") }
            #expect(NSDictionary(dictionary: normalized).isEqual(to: newStop))
        }
    }
    let oldLines = (source["line"] as? [String: Any]).map { [$0] } ?? []
    let newLines = (saved["line"] as? [String: Any]).map { [$0] } ?? []
    let originalLines = oldLines + (source["lines"] as? [[String: Any]] ?? [])
    let returnedLines = newLines + (saved["lines"] as? [[String: Any]] ?? [])
    #expect(originalLines.count == returnedLines.count)
    for (before, after) in zip(originalLines, returnedLines) {
        // Compare original business members while permitting added defaults.
        for key in ["name", "notes", "s1gui_line_extension"] where before[key] != nil {
            #expect(NSDictionary(dictionary: [key: before[key]!]).isEqual(to: [key: after[key] as Any]))
        }
        let oldStations = before["stations"] as? [[String: Any]] ?? []
        let newStations = after["stations"] as? [[String: Any]] ?? []
        #expect(oldStations.count == newStations.count)
        for (oldStation, newStation) in zip(oldStations, newStations) {
            for (key, value) in oldStation {
                // RailStation::fromJson reads absent tracks with QJsonValue::toArray(),
                // which is empty; compare this member semantically, not by presence.
                if key == "tracks", let tracks = value as? [String], tracks.isEmpty {
                    #expect((newStation["tracks"] as? [String] ?? []).isEmpty)
                    continue
                }
                #expect(NSDictionary(dictionary: [key: value]).isEqual(to: [key: newStation[key] as Any]), "\(name): station.\(key)")
            }
        }
    }
    for key in ["markdown", "config", "s1gui_root_extension"] where source[key] != nil {
        #expect(NSDictionary(dictionary: [key: source[key]!]).isEqual(to: [key: saved[key] as Any]), "\(name): \(key)")
    }
    if source["config"] == nil { #expect(saved["config"] == nil) }
    if let directory = ProcessInfo.processInfo.environment["QETRC_S1GUI_EVIDENCE_DIR"] {
        let url = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try data.write(to: url.appendingPathComponent("\(name)-swift-output.pyetgr"), options: .atomic)
    }
}

// The existing TypeManager probe requires a config object (returns 4 otherwise).
// The genuine upstream sample has no config; do not manufacture one to claim coverage.
@Test(.enabled(if: ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"] != nil), arguments: s1GUICases.filter { $0 != "upstream-sample" })
func s1GUIFixtureQtTypeSemanticComparison(_ name: String) throws {
    func qt(_ data: Data) throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["QETRC_QT_TYPE_CONFIG_PROBE"]))
        let input = Pipe(), output = Pipe()
        process.standardInput = input; process.standardOutput = output
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: data)
        try input.fileHandleForWriting.close()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        return try s1GUIObject(result)
    }
    let input = try s1GUIFixture(name)
    let saved = try QETRCFileEncoder.encode(QETRCFileDecoder.decode(input, fallbackName: name))
    let before = try qt(input), after = try qt(saved)
    let originalStyles = try #require(before["resolved_styles"] as? [String: Any])
    let returnedStyles = try #require(after["resolved_styles"] as? [String: Any])
    #expect(NSDictionary(dictionary: originalStyles).isEqual(to: returnedStyles))
    if let directory = ProcessInfo.processInfo.environment["QETRC_S1GUI_EVIDENCE_DIR"] {
        let url = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (suffix, value) in [("input", before), ("swift-output", after)] {
            try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
                .write(to: url.appendingPathComponent("\(name)-qt-type-\(suffix).json"), options: .atomic)
        }
    }
}
