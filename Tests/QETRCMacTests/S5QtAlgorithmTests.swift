import Foundation
import Testing
@testable import QETRCMac

private let s5HasProbe = ProcessInfo.processInfo.environment["QETRC_QT_ALGORITHM_PROBE"] != nil
private func s5Official(_ document: DiagramDocument, operation: String, fields: [String: Any] = [:]) throws -> [String: Any] {
    let executable = try #require(ProcessInfo.processInfo.environment["QETRC_QT_ALGORITHM_PROBE"])
    var input = fields
    input["operation"] = operation
    input["document"] = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document))
    let process = Process(), pipe = Pipe(), output = Pipe()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("s5-probe-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let stderrURL = directory.appendingPathComponent("stderr")
    FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
    let errors = try FileHandle(forWritingTo: stderrURL)
    defer { try? errors.close() }
    process.executableURL = URL(fileURLWithPath: executable)
    process.standardInput = pipe; process.standardOutput = output; process.standardError = errors
    try process.run()
    try pipe.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]))
    try pipe.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0, "Frozen official algorithm failed; stderr: \((try? String(contentsOf: stderrURL, encoding: .utf8)) ?? "")")
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}
private func s5Document(_ rows: [(String, String)], stations: [Station]? = nil, period: Int = 24) throws -> DiagramDocument {
    let names = stations ?? [Station(name: "甲", kilometer: 0), Station(name: "乙", kilometer: 10), Station(name: "丙", kilometer: 20), Station(name: "丁", kilometer: 30)]
    let railway = Railway(name: "算法线", stations: names)
    let train = Train(number: "S5", category: "", origin: "", destination: "", color: .blue,
                      stops: try rows.map { row in
                          let clock = try #require(QETRCTimeCompatibility.parseASCII(row.1).value)
                          return .init(station: row.0, arrivalTime: .init(clock), departureTime: .init(clock))
                      })
    return DiagramDocument(title: "算法", railways: [railway], pages: [], trains: [train], options: .init(periodHours: period))
}
private func s5CompareStops(_ swift: Train, _ result: [String: Any]) throws {
    let bytes = try JSONSerialization.data(withJSONObject: #require(result["saved"]))
    let official = try #require(QETRCFileDecoder.decode(bytes, fallbackName: "Qt").trains.first)
    #expect(swift.stops.map(\.station) == official.stops.map(\.station))
    #expect(swift.stops.map { $0.arrivalTime.seconds } == official.stops.map { $0.arrivalTime.seconds })
    #expect(swift.stops.map { $0.departureTime.seconds } == official.stops.map { $0.departureTime.seconds })
    #expect(swift.stops.map(\.business) == official.stops.map(\.business))
    #expect(swift.stops.map(\.track) == official.stops.map(\.track))
    #expect(swift.stops.map(\.note) == official.stops.map(\.note))
    #expect(swift.origin == official.origin && swift.destination == official.destination)
}

@Test(.enabled(if: s5HasProbe), arguments: ["midnight", "equal", "unbound", "seconds", "48hours", "reverse", "ordinate", "ordinate-zero", "ordinate-symmetric-up-first"])
func s5QtInterpolation(_ scenario: String) throws {
    var rows = [("甲", "23:50:00"), ("丙", "00:10:00")], period = 24
    switch scenario {
    case "equal": rows = [("甲", "08:00:00"), ("丙", "08:00:00")]
    case "unbound": rows = [("甲", "08:00:00"), ("外站", "08:04:00"), ("丙", "08:20:00")]
    case "seconds": rows = [("甲", "08:00:01"), ("丙", "08:00:04")]
    case "48hours": rows = [("甲", "47:50:00"), ("丙", "00:10:00")]; period = 48
    case "reverse": rows.reverse()
    default: break
    }
    var doc = try s5Document(rows, period: period)
    if scenario.hasPrefix("ordinate") {
        let first = scenario == "ordinate-zero" ? 0 : 200
        doc.railways[0].ordinateRulerName = "纵坐标"
        doc.railways[0].rulers = [.init(name: "纵坐标", intervals: [
            .init(from: "甲", to: "乙", runtime: first, startAllowance: 120, stopAllowance: 0),
            .init(from: "乙", to: "丙", runtime: 600, startAllowance: 0, stopAllowance: 0),
            .init(from: "丙", to: "丁", runtime: 600, startAllowance: 0, stopAllowance: 0)])]
    }
    if scenario == "ordinate-symmetric-up-first" {
        doc.railways[0].rulers[0].different = false
        doc.railways[0].rulers[0].intervals.insert(.init(from: "乙", to: "甲", runtime: 1200, startAllowance: 0, stopAllowance: 0), at: 0)
    }
    let result = try s5Official(doc, operation: "interpolate")
    var train = doc.trains[0]
    let count = TimetableInterpolation.interpolate(train: &train, on: doc.railways[0], periodHours: period)
    #expect(count == result["inserted"] as? Int)
    try s5CompareStops(train, result)
}

@Test(.enabled(if: s5HasProbe), arguments: ["ordered", "swap", "midnight", "head", "fielded", "threshold"])
func s5QtCorrection(_ scenario: String) throws {
    var rows = [("甲", "10:00:00"), ("丙", "10:20:00"), ("乙", "10:10:00"), ("丁", "10:30:00")]
    switch scenario {
    case "ordered": rows.swapAt(1, 2)
    case "midnight": rows = [("甲", "23:50:00"), ("乙", "00:10:00")]
    case "head": rows = [("乙", "10:10:00"), ("丙", "10:20:00"), ("甲", "10:00:00"), ("丁", "10:30:00")]
    case "fielded": rows[0].0 = "甲::客场"
    case "threshold": rows = [("甲", "00:00:00"), ("乙", "12:12:00"), ("丙", "12:12:01")]
    default: break
    }
    var doc = try s5Document(rows)
    doc.trains[0].stops[0].note = "整条记录"; doc.trains[0].stops[1].track = "3"
    let result = try s5Official(doc, operation: "correct")
    var train = doc.trains[0]
    let changed = TrainOperations.correctTimetable(&train) > 0
    #expect(changed == result["changed"] as? Bool)
    try s5CompareStops(train, result)
}

@Test(.enabled(if: s5HasProbe), arguments: ["mode", "three-types", "four-means", "cut-seconds", "cut-std", "no-samples", "filtered", "precision", "zero"])
func s5QtRuler(_ scenario: String) throws {
    var doc = try s5Document([("甲", "00:00:00"), ("乙", "00:10:00")], stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    var samples: [(Int, Int)] = [(0, 600), (0, 840)]
    var options = RulerSynthesis.Options()
    switch scenario {
    case "three-types": samples = [(0, 600), (1, 700), (2, 800)]
    case "four-means": samples = [(0, 600), (1, 700), (2, 800), (3, 900)]; options.useAverage = true
    case "cut-seconds": samples = [(0, 600), (0, 610), (0, 620), (0, 3600)]; options.useAverage = true; options.cutSeconds = 800
    case "cut-std": samples = [(0, 600), (0, 610), (0, 620), (0, 3600)]; options.useAverage = true; options.cutStd = 1
    case "no-samples": samples = []
    case "filtered": options.cutCount = 2
    case "precision": samples = [(0, 603), (0, 610)]; options.precision = 10; options.useAverage = true
    case "zero": samples = [(0, 0)]; options.defaultStart = 0; options.defaultStop = 0
    default: break
    }
    doc.trains = samples.enumerated().map { i, sample in
        let first = TrainTimeValue(secondsSinceStart: 0)!, last = TrainTimeValue(secondsSinceStart: Int64(sample.1))!
        return Train(number: "样本\(i)", category: "", origin: sample.0 & 1 != 0 ? "甲" : "", destination: sample.0 & 2 != 0 ? "乙" : "", color: .blue,
            stops: [.init(station: "甲", arrivalTime: .init(first), departureTime: .init(first)), .init(station: "乙", arrivalTime: .init(last), departureTime: .init(last))])
    }
    if doc.trains.isEmpty { doc.trains = [Train(number: "空样本", category: "", origin: "", destination: "", color: .blue, stops: [])] }
    let result = try s5Official(doc, operation: "ruler", fields: ["average": options.useAverage, "default_start": options.defaultStart,
        "default_stop": options.defaultStop, "cut_std": options.cutStd, "cut_seconds": options.cutSeconds, "precision": options.precision, "cut_count": options.cutCount])
    let expected = try #require(result["intervals"] as? [[String: Any]])
    let actual = try RulerSynthesis.reports(railway: doc.railways[0], trains: doc.trains, options: options)
    #expect(actual.count == expected.count)
    for row in actual {
        let match = try #require(expected.first { $0["from"] as? String == row.from && $0["to"] as? String == row.to })
        #expect(row.runtime == match["runtime"] as? Int)
        #expect(row.start == match["start"] as? Int)
        #expect(row.stop == match["stop"] as? Int)
        let source = try #require(match["samples"] as? [[String: Any]])
        #expect(row.samples.count == source.count)
        #expect(row.hasSamples == !source.isEmpty)
        for sample in row.samples {
            let name = try #require(doc.trains.first { $0.id == sample.trainID }?.number)
            let counterpart = try #require(source.first { $0["train"] as? String == name })
            #expect(sample.seconds == counterpart["seconds"] as? Int)
            #expect(sample.attachment == counterpart["attach"] as? Int)
        }
    }
}

@Test(.enabled(if: s5HasProbe)) func s5QtGlobalInterpolationBridgesTransferAndEmptySegments() throws {
    let rails = [Railway(name: "一线", stations: [.init(name: "甲", kilometer: 0), .init(name: "接一", kilometer: 10)]),
                 Railway(name: "二线", stations: [.init(name: "接一", kilometer: 0), .init(name: "接二", kilometer: 10)]),
                 Railway(name: "三线", stations: [.init(name: "接二", kilometer: 0), .init(name: "丁", kilometer: 10)])]
    var doc = try s5Document([("甲", "23:30:00"), ("丁", "00:30:00")])
    doc.railways = rails
    doc.paths = [.init(name: "跨三线", note: "", startStation: "甲", segments: [
        .init(railwayName: "一线", endStation: "接一"), .init(railwayName: "二线", endStation: "接二"),
        .init(railwayName: "三线", endStation: "丁")], trainNumbers: ["S5"], valid: true)]
    doc.resolvePathReferences()
    let result = try s5Official(doc, operation: "interpolate")
    let graph = TrainRailwayBinding.bind(document: doc)
    var train = doc.trains[0]
    let inserted = TimetableInterpolation.interpolateGlobally(train: &train, document: doc, binding: try #require(graph.trains[train.id]))
    #expect(inserted == result["inserted"] as? Int)
    try s5CompareStops(train, result)
}

@Test(.enabled(if: s5HasProbe), arguments: ["clear", "gap", "cover", "opposing", "midnight", "middle-anchor", "stop-adjust", "fixed", "partial", "hidden", "forbid", "cross-forbid", "middle-anchor-gap", "anchor-arrival"])
func s5QtGreedyEngine(_ scenario: String) throws {
    var doc = try s5Document([("甲", "08:00:00"), ("丙", "08:20:00")], stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10, prevSingle: true), .init(name: "丙", kilometer: 20, prevSingle: true)])
    let ruler = Ruler(name: "S5标尺", intervals: [
        .init(from: "甲", to: "乙", runtime: 600, startAllowance: 30, stopAllowance: 40),
        .init(from: "乙", to: "丙", runtime: 600, startAllowance: 30, stopAllowance: 40)], different: false)
    doc.railways[0].rulers = [ruler]
    doc.trains[0].origin = "甲"; doc.trains[0].destination = "丙"
    var anchor = 0, clock = TrainTimeValue(secondsSinceStart: 28_800)!, gap: Int64 = 360
    var stations: [Int: GreedyPaintEngine.StationConfig] = [:]
    if ["clear", "partial", "stop-adjust", "forbid", "middle-anchor", "cross-forbid", "anchor-arrival"].contains(scenario) { doc.trains[0].stops = [] }
    switch scenario {
    case "cover": gap = 0
    case "opposing":
        doc.trains[0].stops.reverse()
        doc.trains[0].stops[0].arrivalTime = .init(TrainTimeValue(secondsSinceStart: 29_100)!)
        doc.trains[0].stops[0].departureTime = doc.trains[0].stops[0].arrivalTime
        doc.trains[0].stops[1].arrivalTime = .init(TrainTimeValue(secondsSinceStart: 30_300)!)
        doc.trains[0].stops[1].departureTime = doc.trains[0].stops[1].arrivalTime
        doc.trains[0].origin = "丙"; doc.trains[0].destination = "甲"
    case "midnight":
        clock = TrainTimeValue(secondsSinceStart: 86_280)!
        for i in doc.trains[0].stops.indices {
            let t = TrainTimeValue(secondsSinceStart: i == 0 ? 86_340 : 1_140)!
            doc.trains[0].stops[i].arrivalTime = .init(t); doc.trains[0].stops[i].departureTime = .init(t)
        }
    case "middle-anchor", "middle-anchor-gap", "anchor-arrival":
        anchor = 1
        if scenario == "anchor-arrival" { stations[1] = .init(stopSeconds: 73) }
    case "stop-adjust": stations[1] = .init(stopSeconds: 73, track: "2", adjustSeconds: 3)
    case "fixed": stations[0] = .init(fixed: true)
    case "hidden": doc.trains[0].visible = false
    case "partial": doc.railways[0].rulers[0].intervals.removeLast()
    case "forbid": doc.railways[0].forbids = [.init(name: "综合维修", from: "甲", to: "乙", start: 480, end: 495)]
    case "cross-forbid":
        clock = TrainTimeValue(secondsSinceStart: 85_500)!
        doc.railways[0].forbids = [.init(name: "综合维修", from: "甲", to: "乙", start: 1420, end: 20)]
    default: break
    }
    var request = GreedyPaintEngine.Request(railway: doc.railways[0], ruler: doc.railways[0].rulers[0], direction: 0,
        start: 0, end: 2, anchor: anchor, anchorTime: clock, localStarting: true, localTerminal: true,
        stations: stations, gapSeconds: gap)
    request.maxBackoffs = 3
    request.anchorAsArrival = scenario == "anchor-arrival"
    let configs = stations.map { index, value -> [String: Any] in ["station": doc.railways[0].stations[index].name,
        "stop_seconds": value.stopSeconds, "fixed": value.fixed, "track": value.track, "adjust_seconds": value.adjustSeconds] }
    let official = try s5Official(doc, operation: "greedy", fields: ["ruler_name": "S5标尺", "start": "甲", "end": "丙",
        "anchor": doc.railways[0].stations[anchor].name, "anchor_time": TrainTimeCalculations.display(clock.secondsSinceStart!),
        "gap_seconds": gap, "station_configs": configs, "use_forbids": true, "anchor_arrival": request.anchorAsArrival])
    let engine = try #require(GreedyPaintEngine(document: doc, request: request))
    let actual = engine.paint()
    let ok = try #require(official["success"] as? Bool)
    if scenario == "partial" { #expect(ok && actual.status == .partial) }
    else { #expect(ok == (actual.status == .complete)) }
    guard ok else { return }
    let painted = try #require(official["painted"] as? [String: Any])
    let expected = try #require(painted["timetable"] as? [[String: Any]])
    #expect(actual.stops.count == expected.count)
    for (a, b) in zip(actual.stops, expected) {
        #expect(a.station == b["zhanming"] as? String)
        let arrivalText = try #require(b["ddsj"] as? String), departureText = try #require(b["cfsj"] as? String)
        let expectedArrival = try #require(QETRCTimeCompatibility.parseASCII(arrivalText).value).secondsSinceStart
        let expectedDeparture = try #require(QETRCTimeCompatibility.parseASCII(departureText).value).secondsSinceStart
        #expect(a.arrivalTime.seconds == expectedArrival)
        #expect(a.departureTime.seconds == expectedDeparture)
        // Frozen TrainStation::toJson omits false business / empty track;
        // fromJson restores false/empty. Compare their effective semantics.
        #expect(a.business == (b["business"] as? Bool ?? false))
        #expect(a.track == (b["track"] as? String ?? ""))
    }
}

@Test(.enabled(if: s5HasProbe)) func s5QtAxisMatchesEqualOrdinateCalculatedPass() throws {
    var doc = try s5Document([("甲", "08:00:00"), ("丙", "08:20:00")], stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    doc.railways[0].ordinateRulerName = "纵"
    doc.railways[0].rulers = [.init(name: "纵", intervals: [
        .init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0),
        .init(from: "乙", to: "丙", runtime: 0, startAllowance: 120, stopAllowance: 0)])]
    let expected = try s5Official(doc, operation: "axis")
    let events = try #require(expected["events"] as? [[String: Any]])
    let result = try #require(GreedyEventAxis.build(document: doc, railway: doc.railways[0], excluding: nil, defaultGap: 360, constraints: [:]))
    for index in doc.railways[0].stations.indices {
        let qt = events.filter { $0["station"] as? String == doc.railways[0].stations[index].name }
        let swift = result.events[index] ?? []
        #expect(swift.count == qt.count)
        for (a, b) in zip(swift, qt) {
            #expect(a.time == (b["time"] as? NSNumber)?.int64Value)
            #expect(a.position == b["position"] as? Int)
            #expect(a.append == b["append"] as? Bool)
        }
    }
}

@Test(.enabled(if: s5HasProbe)) func s5QtSymmetricRulerUsesDownValuesEvenWithExplicitUpNodes() throws {
    var doc = try s5Document([], stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let ruler = Ruler(name: "对称", intervals: [
        .init(from: "乙", to: "甲", runtime: 1200, startAllowance: 0, stopAllowance: 0),
        .init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)], different: false)
    doc.railways[0].rulers = [ruler]
    let reference = try s5Official(doc, operation: "greedy", fields: ["ruler_name": "对称", "up": true,
        "start": "乙", "end": "甲", "anchor": "乙", "anchor_time": "08:00:00", "gap_seconds": 360])
    let request = GreedyPaintEngine.Request(railway: doc.railways[0], ruler: ruler, direction: 1, start: 1, end: 0,
        anchor: 1, anchorTime: TrainTimeValue(secondsSinceStart: 28_800)!, localStarting: true, localTerminal: true)
    let result = try #require(GreedyPaintEngine(document: doc, request: request)).paint()
    let painted = try #require(reference["painted"] as? [String: Any])
    let stops = try #require(painted["timetable"] as? [[String: Any]])
    let text = try #require(stops.last?["ddsj"] as? String)
    let qtArrival = try #require(QETRCTimeCompatibility.parseASCII(text).value).secondsSinceStart
    #expect(result.status == .complete)
    #expect(result.stops.last?.arrivalTime.seconds == qtArrival)
    #expect(qtArrival == Int64(29_400))
}

@Test(.enabled(if: s5HasProbe)) func s5QtGlobalInterpolationUsesOfficialPartialCounterDenominator() throws {
    let rails = [Railway(name: "上行线", stations: [.init(name: "接", kilometer: 0), .init(name: "丙", kilometer: 20, counter: 200)]),
                 Railway(name: "下行线", stations: [.init(name: "接", kilometer: 0), .init(name: "丁", kilometer: 20)])]
    var doc = try s5Document([("丙", "08:00:00"), ("丁", "08:40:00")])
    doc.railways = rails
    doc.paths = [.init(name: "径路", note: "", startStation: "丙", segments: [
        .init(railwayName: "上行线", endStation: "接", direction: 1), .init(railwayName: "下行线", endStation: "丁")], trainNumbers: ["S5"], valid: true)]
    doc.resolvePathReferences()
    let qt = try s5Official(doc, operation: "interpolate"), graph = TrainRailwayBinding.bind(document: doc)
    var train = doc.trains[0]
    let count = TimetableInterpolation.interpolateGlobally(train: &train, document: doc, binding: try #require(graph.trains[train.id]))
    #expect(count == qt["inserted"] as? Int)
    try s5CompareStops(train, qt)
}

@Test(.enabled(if: s5HasProbe), arguments: [false, true])
func s5QtRulerTargetMatchesAdjacentStationBeforeDistantExactName(_ duplicate: Bool) throws {
    var doc = try s5Document([], stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10),
        .init(name: "丙", kilometer: 20), .init(name: "乙::场", kilometer: 30)])
    var nodes: [RulerInterval] = []
    if duplicate { nodes.append(.init(from: "甲", to: "乙", runtime: 100, startAllowance: 0, stopAllowance: 0)) }
    nodes += [.init(from: "甲", to: "乙::场", runtime: 600, startAllowance: 0, stopAllowance: 0),
              .init(from: "乙", to: "丙", runtime: 600, startAllowance: 0, stopAllowance: 0)]
    let ruler = Ruler(name: "邻站解析", intervals: nodes)
    doc.railways[0].rulers = [ruler]
    let qt = try s5Official(doc, operation: "greedy", fields: ["ruler_name": ruler.name, "start": "甲", "end": "丙",
        "anchor": "甲", "anchor_time": "08:00:00", "gap_seconds": 360])
    let request = GreedyPaintEngine.Request(railway: doc.railways[0], ruler: ruler, direction: 0, start: 0, end: 2,
        anchor: 0, anchorTime: TrainTimeValue(secondsSinceStart: 28_800)!, localStarting: true, localTerminal: true)
    let output = try #require(GreedyPaintEngine(document: doc, request: request)).paint()
    let painted = try #require(qt["painted"] as? [String: Any]), rows = try #require(painted["timetable"] as? [[String: Any]])
    let text = try #require(rows.last?["ddsj"] as? String), arrival = try #require(QETRCTimeCompatibility.parseASCII(text).value).secondsSinceStart
    #expect(qt["success"] as? Bool == true && output.status == .complete)
    #expect(output.stops.last?.arrivalTime.seconds == arrival)
    #expect(AlgorithmRulerLookup.node(in: ruler, railway: doc.railways[0], from: 0, to: 1)?.runtime == 600)
    #expect(ruler.intervals == nodes) // Derived normalization never rewrites wire nodes.
}
