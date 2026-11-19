import Foundation
import Testing
@testable import QETRCMac

private func integrationDocument(_ time: String) throws -> DiagramDocument {
    let input = #"{"trains":[{"checi":["S3"],"timetable":[{"zhanming":"甲","ddsj":TIME,"cfsj":"08:01:00"}]}]}"#
        .replacingOccurrences(of: "TIME", with: time)
    return try QETRCFileDecoder.decode(Data(input.utf8), fallbackName: "S3")
}

@Test func s3IntegrationJSONSecondCarryUsesOfficialParser() throws {
    let document = try integrationDocument(#""08:00:60""#)
    #expect(document.trains[0].stops[0].arrival == 481)
    #expect(document.trains[0].stops[0].arrivalSecond == 0)
}

@Test func s3IntegrationInvalidOriginalSurvivesUnrelatedEdit() throws {
    var document = try integrationDocument(#""bad""#)
    document.trains[0].stops[0].note = "仅备注"
    let root = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document)) as? [String: Any])
    let train = try #require((root["trains"] as? [[String: Any]])?.first)
    let stop = try #require((train["timetable"] as? [[String: Any]])?.first)
    #expect(stop["ddsj"] as? String == "bad")
    #expect(stop["note"] as? String == "仅备注")
}

@Test func s3IntegrationExchangePreservesExcludedBoundarySeconds() throws {
    var first = try integrationDocument(#""08:00:11""#).trains[0]
    var second = try integrationDocument(#""09:00:47""#).trains[0]
    first.stops[0].departureSecond = 13
    second.stops[0].departureSecond = 53
    #expect(TrainOperations.exchangeInterval(&first, range: 0...0, with: &second, range: 0...0,
                                             includeStart: false, includeEnd: false))
    #expect(first.stops[0].arrivalSecond == 11)
    #expect(first.stops[0].departureSecond == 13)
    #expect(second.stops[0].arrivalSecond == 47)
    #expect(second.stops[0].departureSecond == 53)
}

@Test(arguments: ["null", "\"\"", "\"bad\"", "17", "{\"extension\":true}"])
func s3IntegrationTimeProvenanceIsNotMidnight(_ field: String) throws {
    let document = try integrationDocument(field)
    let stop = document.trains[0].stops[0]
    #expect(stop.arrivalTime.status == ((field == "null" || field == "\"\"") ? .unknown : .invalid))
    #expect(stop.arrivalTime.clock == nil)
    let reopened = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document), fallbackName: "reopen")
    #expect(reopened.trains[0].stops[0].arrivalTime == stop.arrivalTime)
}

@Test func s3IntegrationRealMidnightIsKnownAndMissingRemainsMissing() throws {
    let midnight = try integrationDocument(#""00:00:00""#).trains[0].stops[0]
    #expect(midnight.arrivalTime.status == .known && midnight.arrivalTime.seconds == 0)
    let data = Data(#"{"trains":[{"checi":["M"],"timetable":[{"zhanming":"甲"}]}]}"#.utf8)
    let missing = try QETRCFileDecoder.decode(data, fallbackName: "missing")
    let root = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(missing)) as? [String: Any])
    let row = try #require(((root["trains"] as? [[String: Any]])?.first?["timetable"] as? [[String: Any]])?.first)
    #expect(row["ddsj"] == nil && row["cfsj"] == nil)
    #expect(missing.trains[0].stops[0].arrivalTime.status == .unknown)
}

@Test func s3IntegrationSecondsDriveBusinessEventsMetricsAndRuler() throws {
    let railway = Railway(name: "秒线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1), .init(name: "丙", kilometer: 2)])
    var train = Train(number: "S", category: "", origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480, departureSecond: 50),
                              .init(station: "乙", arrival: 481, departure: 481, arrivalSecond: 10, departureSecond: 20),
                              .init(station: "丙", arrival: 482, departure: 482)])
    var trains = [train]
    TrainOperations.autoBusiness(trains: &trains, on: railway)
    #expect(trains[0].stops[1].business)
    #expect(DiagramAnalysis.stationEvents(on: railway, trains: [train], station: "乙").count == 2)
    #expect(TrainMetrics.intervals(for: train, railways: [railway]).first?.speed == 180)
    #expect(try RulerSynthesis.synthesize(name: "秒", railway: railway, trains: [train], options: .init(defaultStart: 0, defaultStop: 0)).intervals.first?.runtime == 20)
    train.stops[1].departureSecond = 10
    #expect(!train.stops[1].hasStop)
}

@Test(arguments: ["08:00:xx", "-01:00", "08::30", "08:00:60"])
func s3IntegrationPermissiveQtInputKeepsOriginalAndProtectsSource(_ text: String) throws {
    let field = String(data: try JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), encoding: .utf8)!
    let input = try integrationDocument(field)
    let stop = input.trains[0].stops[0]
    #expect(stop.arrivalTime.status == .known && stop.arrivalTime.hasNonstandardOriginal)
    #expect(stop.arrivalTime.jsonValue() as? String == text)
    #expect(stop.arrivalTime.clock == QETRCTimeCompatibility.parseASCII(text).value)
    let bytes = try QETRCFileEncoder.encode(input)
    let diagnostics = try QETRCFileDecoder.decodeWithDiagnostics(bytes, fallbackName: "source").diagnostics
    #expect(diagnostics.contains { $0.code == .nonstandardTime })
    #expect(ImportSafetyPolicy.evaluate(diagnostics) == .requiresSaveAs)
}

@Test(arguments: ["0", "-1", "9007199254740993", "1e100", "\"bad\"", "null"])
func s3IntegrationInvalidPeriodPreservesRawAndRefusesCalculation(_ field: String) throws {
    let bytes = Data((#"{"options":{"period_hours":FIELD},"trains":[]}"#).replacingOccurrences(of: "FIELD", with: field).utf8)
    let loaded = try QETRCFileDecoder.decodeWithDiagnostics(bytes, fallbackName: "period")
    #expect(loaded.diagnostics.contains { $0.code == .invalidTimePeriod })
    #expect(ImportSafetyPolicy.evaluate(loaded.diagnostics) == .requiresSaveAs)
    let source = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    let saved = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(loaded.document)) as? [String: Any])
    #expect(NSDictionary(dictionary: try #require(source["options"] as? [String: Any]))["period_hours"] as? NSObject
            == NSDictionary(dictionary: try #require(saved["options"] as? [String: Any]))["period_hours"] as? NSObject)
    #expect(TrainTimeCalculations.expand([], periodHours: loaded.document.options.periodHours) == nil)
}

@Test(arguments: ["08:00", "08:00:17", "47:59:50"])
func s3IntegrationCompletedEditorInput(_ text: String) {
    #expect(QETRCTimeCompatibility.parseEditor(text, periodHours: 48) != nil)
}

@Test(arguments: ["", "8:", "8:0", "08:00:", "08:60", "08:00:60", "bad", "-01:00", "08::30", "９:００", "48:00:00", "999999999999999999:00"])
func s3IntegrationEditorRejectsIncompleteOrUnsafeDraft(_ text: String) {
    #expect(QETRCTimeCompatibility.parseEditor(text, periodHours: 48) == nil)
}

@Test func s3IntegrationFailedCSVImportIsAtomicAndUnknownExportRefused() throws {
    var document = try integrationDocument(#""08:00:11""#)
    let before = try QETRCFileEncoder.encode(document)
    #expect(throws: CSVExchange.CSVError.self) {
        try CSVExchange.importTimetable("S3,乙,08:02:17,08:03:31\nS3,丙,bad,09:00", into: &document)
    }
    #expect(try QETRCFileEncoder.encode(document) == before)
    let invalid = try integrationDocument(#""bad""#)
    #expect(throws: TimeExchangeValidation.Failure.self) { try CSVExchange.timetableCSV(for: invalid.trains) }
    #expect(throws: TimeExchangeValidation.Failure.self) { try TRCExchange.encode(invalid, railway: invalid.railway) }
    #expect(throws: TimeExchangeValidation.Failure.self) { try CSVExchange.eventCSV(for: invalid.trains) }
}

@Test func s3IntegrationExchangeFormatsKeepFullSecondsAndRejectPartialImport() throws {
    let document = try integrationDocument(#""25:00:11""#)
    let trc = try TRCExchange.encode(document, railway: document.railway)
    let reopened = try TRCExchange.decode(trc, fallbackName: "TRC")
    #expect(reopened.trains[0].stops == document.trains[0].stops)
    let broken = String(data: trc, encoding: .utf8)!.replacingOccurrences(of: "25:00:11", with: "bad")
    #expect(throws: TRCExchange.TRCError.self) { try TRCExchange.decode(Data(broken.utf8), fallbackName: "TRC") }
    let trf = "trf2,S3,,,\n甲\n乙\n甲,25:00:11,25:01:29,true,NA,2\n乙,25:02:39,25:03:41,true"
    let train = try TRFExchange.decode(Data(trf.utf8), fallbackName: "TRF")
    #expect(train.stops[0].arrivalTime.seconds == 90_011 && train.stops[1].departureTime.seconds == 90_221)
    #expect(throws: TRFExchange.Error.self) { try TRFExchange.decode(Data(trf.replacingOccurrences(of: "25:03:41", with: "bad").utf8), fallbackName: "TRF") }
}

@Test @MainActor func s3IntegrationEditsUndoRedoPreserveInvalidProvenanceAndEndpoints() throws {
    let document = try integrationDocument(#""bad""#)
    let workspace = DiagramWorkspace(document: document)
    let train = document.trains[0]
    let initial = workspace.session.revision
    var stop = train.stops[0]
    stop.note = "独立备注"
    workspace.updateStop(in: train.id, at: 0, to: stop)
    #expect(workspace.document.trains[0].origin.isEmpty && workspace.document.trains[0].destination.isEmpty)
    #expect(workspace.document.trains[0].stops[0].arrivalTime.isInvalid)
    workspace.undo()
    #expect(workspace.session.currentStateID == initial.stateID && workspace.session.canRedo)
    let revision = workspace.session.revision
    workspace.updateStop(in: train.id, at: 0, to: train.stops[0])
    workspace.shiftTrain(train.id, by: 5)
    workspace.addStop(to: train.id) // departure is known: this operation is independent of invalid arrival.
    workspace.undo()
    #expect(workspace.document.trains[0].stops.count == 1)
    // Branch edit deliberately replaces the invalid arrival with a complete value.
    var fixed = workspace.document.trains[0].stops[0]
    fixed.arrivalTime = .init(try #require(QETRCTimeCompatibility.parseEditor("08:00:17", periodHours: 24)))
    workspace.updateStop(in: train.id, at: 0, to: fixed)
    #expect(workspace.session.revision != revision)
    workspace.undo()
    #expect(workspace.document.trains[0].stops[0].arrivalTime.isInvalid)
    workspace.redo()
    #expect(workspace.document.trains[0].stops[0].arrivalTime.seconds == 28_817)
}

@Test @MainActor func s3IntegrationRefusedAndNoOpEditsKeepRedo() throws {
    let document = try integrationDocument(#""08:00:17""#)
    let workspace = DiagramWorkspace(document: document)
    let train = document.trains[0]
    var stop = train.stops[0]; stop.note = "history"
    workspace.updateStop(in: train.id, at: 0, to: stop)
    workspace.undo()
    let revision = workspace.session.revision
    var invalid = train.stops[0]; invalid.arrivalTime = .imported("bad")
    workspace.updateStop(in: train.id, at: 0, to: invalid)
    workspace.updateStop(in: train.id, at: 0, to: train.stops[0])
    workspace.shiftTrain(train.id, by: 1_440)
    workspace.shiftStop(train.id, 0, by: 1_440)
    workspace.autoSetBusinessStops()
    workspace.correctAllTimetables()
    #expect(workspace.session.revision == revision && workspace.session.canRedo)
    var stale = train.stops[0]; stale.note = "stale"
    workspace.updateStop(in: train.id, at: 0, to: stale, expected: stop)
    #expect(workspace.session.revision == revision && workspace.session.canRedo)
}

@Test func s3IntegrationRecordedTimeCodablePreservesClassification() throws {
    for original: Any? in [nil, NSNull(), "", "bad", "00:00:00", "08::30", "47:59:50", 7] {
        let time = RecordedTrainTime.imported(original)
        #expect(try JSONDecoder().decode(RecordedTrainTime.self, from: JSONEncoder().encode(time)) == time)
    }
    let forged = Data(#"{"storage":0,"status":"invalid","original":{"missing":{}}}"#.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(RecordedTrainTime.self, from: forged) }
}

@Test @MainActor func s3IntegrationAppendStopKeepsSecondsAndRejectsUnknownWithoutHistory() throws {
    var document = try integrationDocument(#""08:00:11""#)
    document.trains[0].stops[0].departureSecond = 37
    let workspace = DiagramWorkspace(document: document)
    let trainID = document.trains[0].id
    workspace.addStop(to: trainID)
    #expect(workspace.document.trains[0].stops[1].arrivalTime.seconds == 29_497)
    workspace.undo()
    #expect(workspace.session.canRedo)
    var unknown = document
    unknown.trains[0].stops[0].departureTime = .imported(nil)
    let other = DiagramWorkspace(document: unknown)
    let revision = other.session.revision
    other.addStop(to: trainID)
    #expect(other.session.revision == revision && other.document.trains[0].stops.count == 1)
}

@Test @MainActor func s3IntegrationAmbiguousCleanupAndMergeRefuseWithoutLosingFields() throws {
    var document = try integrationDocument(#""08:00:00""#)
    document.trains[0].stops[0].departureTime = .imported("bad")
    let otherStop = TimetableStop(station: "甲", arrival: 481, departure: 482)
    document.trains[0].stops.append(otherStop)
    var train = document.trains[0]
    let original = train.stops
    TrainOperations.removeConsecutiveDuplicateStops(from: &train)
    #expect(train.stops == original)
    var next = try integrationDocument(#""08:01:00""#).trains[0]; next.number = "NEXT"
    document.trains.append(next)
    // Make the ambiguous record the actual handover, so it would be discarded.
    document.trains[0].stops = [original[0]]
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = document.trains[0].id
    let revision = workspace.session.revision
    #expect(!workspace.mergeSelectedTrain(with: next.id))
    #expect(workspace.session.revision == revision && workspace.document.trains.count == 2)
    #expect(workspace.document.trains[0].stops[0].departureTime.isInvalid)
}

@Test @MainActor func s3IntegrationLegacyExpandedAlgorithmCandidatesAreNotCommittedAsClocks() {
    let railway = Railway(name: "跨期", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1), .init(name: "丙", kilometer: 2)])
    let train = Train(number: "S3", category: "", origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 1439, departure: 1439, arrivalSecond: 50, departureSecond: 50),
                              .init(station: "丙", arrival: 0, departure: 0, arrivalSecond: 30, departureSecond: 30)])
    let document = DiagramDocument(title: "跨期", railways: [railway], pages: [], trains: [train])
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = train.id
    let revision = workspace.session.revision
    workspace.interpolateSelectedTrain()
    // S3 isolated the old out-of-period candidate. S5 now produces the official
    // normalized midpoint and commits one transaction instead of rejecting it.
    #expect(workspace.session.revision != revision)
    #expect(workspace.document.trains[0].stops.count == 3)
    #expect(workspace.document.trains[0].stops[1].arrivalTime.seconds == Int64(10))
    #expect(workspace.document.trains[0].stops.first == train.stops.first && workspace.document.trains[0].stops.last == train.stops.last)
    let interpolatedRevision = workspace.session.revision, interpolated = workspace.document.trains[0].stops
    workspace.correctAllTimetables()
    #expect(workspace.session.revision == interpolatedRevision && workspace.document.trains[0].stops == interpolated)
}

@Test @MainActor func s3IntegrationRealSaveServiceKeepsRawAndProtectsOriginal() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s3-save-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("original.pyetgr")
    let target = directory.appendingPathComponent("safe.pyetgr")
    let data = try QETRCFileEncoder.encode(integrationDocument(#""bad""#))
    try data.write(to: source, options: .withoutOverwriting)
    let workspace = DiagramWorkspace(document: .preview)
    workspace.open(source)
    #expect(workspace.sourceURL == source && workspace.session.importSafetyPolicy == .requiresSaveAs)
    let train = try #require(workspace.document.trains.first)
    var stop = train.stops[0]; stop.note = "保存服务"
    workspace.updateStop(in: train.id, at: 0, to: stop)
    var refused = false
    workspace.session.saveService.save(to: source) { if case .failure = $0 { refused = true } }
    #expect(refused && workspace.isDirty)
    #expect(try Data(contentsOf: source) == data)
    var success = false
    workspace.session.saveService.save(to: target) { if case .success = $0 { success = true } }
    #expect(success && !workspace.isDirty && workspace.sourceURL == target)
    #expect(try workspace.session.isProtectedImportSource(source))
    let reopened = try QETRCFileDecoder.decode(Data(contentsOf: target), fallbackName: "safe")
    #expect(reopened.trains[0].stops[0].arrivalTime.isInvalid)
    #expect(reopened.trains[0].stops[0].arrivalTime.jsonValue() as? String == "bad")
    #expect(reopened.trains[0].stops[0].note == "保存服务")
    #expect(reopened.trains[0].origin.isEmpty && reopened.trains[0].destination.isEmpty)
}

@Test func s3IntegrationEventsUse48HourPeriodAndExactStopTime() throws {
    var train = try integrationDocument(#""47:59:50""#).trains[0]
    train.stops[0].departureTime = .init(try #require(TrainTimeValue(hours: 0, minutes: 0, seconds: 10)))
    let csv = try CSVExchange.eventCSV(for: [train], periodHours: 48)
    #expect(csv.contains("47:59:50") && csv.contains("48:00:10"))
    #expect(throws: TimeExchangeValidation.Failure.self) { try CSVExchange.eventCSV(for: [train], periodHours: 24) }
}

@Test func s3IntegrationUnknownStopDoesNotClearBusiness() throws {
    var train = try integrationDocument(#""08:00:00""#).trains[0]
    train.stops = [.init(station: "甲", arrival: 480, departure: 480),
                   .init(station: "乙", arrivalTime: .imported("bad"), departureTime: .imported(nil), business: true),
                   .init(station: "丙", arrival: 490, departure: 490)]
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1), .init(name: "丙", kilometer: 2)])
    var trains = [train]
    #expect(TrainOperations.autoBusiness(trains: &trains, on: railway) == 0)
    #expect(trains[0].stops == train.stops)
}

@Test @MainActor func s3IntegrationInvalidRulerSamplingAndRepeatedToolsDoNotCommit() throws {
    var document = DiagramDocument.preview
    document.options.periodHours = 0
    let invalid = DiagramWorkspace(document: document)
    let initial = invalid.session.revision
    let count = invalid.activeRailway.rulers.count
    invalid.synthesizeRuler()
    #expect(invalid.session.revision == initial && invalid.activeRailway.rulers.count == count)
    let train = Train(number: "S3", category: "", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480)])
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1)])
    let workspace = DiagramWorkspace(document: .init(title: "repeat", railways: [railway], pages: [], trains: [train]))
    let ruler = Ruler(name: "精确", intervals: [.init(from: "甲", to: "乙", runtime: 17, startAllowance: 0, stopAllowance: 0)])
    workspace.applyRuler(ruler, to: train.id)
    let applied = workspace.session.revision
    workspace.applyRuler(ruler, to: train.id)
    #expect(workspace.session.revision == applied)
    #expect(workspace.document.trains[0].stops[1].arrivalTime.seconds == 28_817)
}

@Test(arguments: [false, true], [false, true])
func s3IntegrationQtActualIntervalExchangeAndStopSeconds(_ includeStart: Bool, _ includeEnd: Bool) throws {
    guard let probe = ProcessInfo.processInfo.environment["QETRC_QT_TIME_INTEGRATION_PROBE"] else { return }
    var document = try integrationDocument(#""08:00:11""#)
    var other = try integrationDocument(#""09:00:47""#).trains[0]
    other.number = "T2"; other.stops[0].departureSecond = 53
    document.trains.append(other)
    let root = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document))
    let request: [String: Any] = ["document": root, "exchange": true, "include_start": includeStart, "include_end": includeEnd]
    let process = Process(); let input = Pipe(); let output = Pipe()
    process.executableURL = URL(fileURLWithPath: probe)
    process.standardInput = input; process.standardOutput = output
    try process.run()
    input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: request))
    try input.fileHandleForWriting.close()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let object = try #require(JSONSerialization.jsonObject(with: result) as? [String: Any])
    let trains = try #require(object["trains"] as? [[String: Any]])
    var first = document.trains[0]; var second = document.trains[1]
    #expect(TrainOperations.exchangeInterval(&first, range: 0...0, with: &second, range: 0...0, includeStart: includeStart, includeEnd: includeEnd))
    for (swift, qt) in zip([first, second], trains) {
        let row = try #require((qt["stops"] as? [[String: Any]])?.first)
        #expect((row["arrival"] as? NSNumber)?.int64Value == swift.stops[0].arrivalTime.seconds)
        #expect((row["departure"] as? NSNumber)?.int64Value == swift.stops[0].departureTime.seconds)
        #expect(row["stopped"] as? Bool == swift.stops[0].hasStop)
        #expect((row["stop_seconds"] as? NSNumber)?.int64Value == swift.stops[0].arrivalTime.clock?.forwardWithinPeriod(to: swift.stops[0].departureTime.clock!, periodHours: 24)?.seconds)
    }
}

@Test(arguments: [24, 48])
func s3IntegrationQtJSONRoundTripAndCrossCycleRuntime(_ hours: Int) throws {
    guard let probe = ProcessInfo.processInfo.environment["QETRC_QT_TIME_INTEGRATION_PROBE"] else { return }
    let railway = Railway(name: "秒线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1)])
    let train = Train(number: "跨期", category: "", origin: "", destination: "", color: .blue,
                      stops: [.init(station: "甲", arrival: hours * 60 - 1, departure: hours * 60 - 1, arrivalSecond: 50, departureSecond: 50),
                              .init(station: "乙", arrival: 0, departure: 0, arrivalSecond: 10, departureSecond: 20)])
    var document = DiagramDocument(title: "跨期", railways: [railway], pages: [], trains: [train])
    document.options.periodHours = hours
    let root = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document))
    let process = Process(); let input = Pipe(); let output = Pipe()
    process.executableURL = URL(fileURLWithPath: probe)
    process.standardInput = input; process.standardOutput = output
    try process.run()
    input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: ["document": root]))
    try input.fileHandleForWriting.close()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let object = try #require(JSONSerialization.jsonObject(with: result) as? [String: Any])
    let qt = try #require((object["trains"] as? [[String: Any]])?.first)
    #expect(qt["intervals"] as? [Int] == [20])
    let metric = try #require(TrainMetrics.intervals(for: train, railways: [railway], periodHours: hours).first)
    #expect(metric.runtimeSeconds == 20 && metric.speed == 180)
    let saved = try #require(object["saved"] as? [String: Any])
    let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: saved), fallbackName: "Qt")
    #expect(reopened.options.periodHours == hours)
    #expect(reopened.trains[0].stops == train.stops)
    #expect(reopened.trains[0].origin.isEmpty && reopened.trains[0].destination.isEmpty)
}

@Test(arguments: [24, 48], [0, 1, 2, 3])
func s3IntegrationQtUnequalMultiStationExchangeAcrossPeriods(_ hours: Int, _ mask: Int) throws {
    guard let probe = ProcessInfo.processInfo.environment["QETRC_QT_TIME_INTEGRATION_PROBE"] else { return }
    let period = Int64(hours) * 3_600
    func stop(_ station: String, _ arrival: Int64, _ departure: Int64) -> TimetableStop {
        .init(station: station, arrivalTime: .init(TrainTimeValue(secondsSinceStart: arrival)!),
              departureTime: .init(TrainTimeValue(secondsSinceStart: departure)!),
              business: true, track: "2", note: "原记录-\(station)")
    }
    let first = Train(number: "A", category: "", origin: "", destination: "", color: .blue,
                      stops: [stop("A1", period - 70, period - 60), stop("A2", 15, 30)])
    let second = Train(number: "B", category: "", origin: "", destination: "", color: .red,
                       stops: [stop("B1", 0, 5), stop("B2", 60, 70), stop("B3", 100, 110)])
    var document = DiagramDocument(title: "不等长跨期", railways: [], pages: [], trains: [first, second])
    document.options.periodHours = hours
    let includeStart = mask & 1 != 0, includeEnd = mask & 2 != 0
    let root = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document))
    let request: [String: Any] = ["document": root, "exchange": true,
                                   "include_start": includeStart, "include_end": includeEnd]
    let process = Process(), input = Pipe(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: probe)
    process.standardInput = input; process.standardOutput = output
    try process.run()
    input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: request))
    try input.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let response = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let saved = try #require(response["saved"] as? [String: Any])
    let qt = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: saved), fallbackName: "Qt")
    var a = first, b = second
    #expect(TrainOperations.exchangeInterval(&a, range: 0...1, with: &b, range: 0...2,
                                             includeStart: includeStart, includeEnd: includeEnd))
    #expect(qt.options.periodHours == hours)
    #expect(a.stops.count == 3 && b.stops.count == 2)
    #expect(a.stops == qt.trains[0].stops && b.stops == qt.trains[1].stops)
    // Endpoints are intentionally outside this comparison: the legacy native
    // exchange resets them, whereas Qt leaves them unchanged (S5 contract).
}

@Test @MainActor func s3IntegrationMinimalStatusFileSaveCheckpointsAndUndo() throws {
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Compatibility/S3Integration/time-status.pyetgr")
    let original = try Data(contentsOf: fixture)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-s3-status-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("source.pyetgr")
    try original.write(to: source, options: .withoutOverwriting)
    let workspace = DiagramWorkspace(document: .preview)
    workspace.open(source)
    let stops = workspace.document.trains.map { $0.stops[0] }
    #expect(stops.map { $0.arrivalTime.status } == [.unknown, .unknown, .known, .invalid])
    #expect(stops[2].arrivalTime.seconds == 0 && stops[2].departureTime.seconds == 0)
    #expect(stops[0].arrivalTime.clock == nil && stops[3].arrivalTime.clock == nil)
    #expect(workspace.session.importSafetyPolicy == .requiresSaveAs)
    let noEdit = directory.appendingPathComponent("no-edit.pyetgr")
    var saved = false
    workspace.session.saveService.save(to: noEdit) { if case .success = $0 { saved = true } }
    #expect(saved && !workspace.isDirty)
    let noEditData = try Data(contentsOf: noEdit)
    let noEditRoot = try #require(JSONSerialization.jsonObject(with: noEditData) as? [String: Any])
    let noEditTrains = try #require(noEditRoot["trains"] as? [[String: Any]])
    let missing = try #require((noEditTrains[0]["timetable"] as? [[String: Any]])?.first)
    #expect(missing["ddsj"] == nil && missing["cfsj"] is NSNull)
    let savedState = workspace.session.revision
    let unknownID = workspace.document.trains[0].id
    var explicit = workspace.document.trains[0].stops[0]
    explicit.arrivalTime = .init(try #require(TrainTimeValue(secondsSinceStart: 0)))
    workspace.updateStop(in: unknownID, at: 0, to: explicit)
    #expect(workspace.isDirty && workspace.document.trains[0].stops[0].arrivalTime.status == .known)
    workspace.undo()
    #expect(workspace.session.currentStateID == savedState.stateID && !workspace.isDirty)
    #expect(workspace.session.generation > savedState.generation && workspace.session.canRedo)
    #expect(workspace.document.trains[0].stops[0].arrivalTime.status == .unknown)
    workspace.redo()
    #expect(workspace.document.trains[0].stops[0].arrivalTime.seconds == 0)
    let invalidID = workspace.document.trains[3].id
    var unrelated = workspace.document.trains[3].stops[0]
    unrelated.note = "仅修改备注"
    workspace.updateStop(in: invalidID, at: 0, to: unrelated)
    let edited = directory.appendingPathComponent("edited.pyetgr")
    var editedSaved = false
    workspace.session.saveService.save(to: edited) { if case .success = $0 { editedSaved = true } }
    #expect(editedSaved && !workspace.isDirty)
    let editedData = try Data(contentsOf: edited)
    let reopened = try QETRCFileDecoder.decode(editedData, fallbackName: "edited")
    #expect(reopened.trains[3].stops[0].arrivalTime.jsonValue() as? String == "bad")
    #expect(reopened.trains[3].stops[0].departureTime.jsonValue() as? Int == 17)
    #expect(reopened.trains[3].stops[0].note == "仅修改备注")
    #expect(reopened.trains[1].stops[0].arrivalTime.jsonValue() as? String == "")
    #expect(reopened.trains[0].stops[0].arrivalTime.seconds == 0)
    #expect(reopened.trains[0].stops[0].departureTime.status == .unknown)
    #expect(try Data(contentsOf: source) == original)
    #expect(try workspace.session.isProtectedImportSource(source))
    if let path = ProcessInfo.processInfo.environment["QETRC_S3_FILE_EVIDENCE"] {
        let evidence = URL(fileURLWithPath: path)
        try original.write(to: evidence.appendingPathComponent("status-input.pyetgr"), options: .withoutOverwriting)
        try noEditData.write(to: evidence.appendingPathComponent("status-no-edit.pyetgr"), options: .withoutOverwriting)
        try editedData.write(to: evidence.appendingPathComponent("status-edited.pyetgr"), options: .withoutOverwriting)
    }
}
