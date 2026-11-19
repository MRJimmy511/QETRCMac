import Foundation
import Testing
@testable import QETRCMac

/// Optional in ordinary development; the formal S4 runner must supply and
/// identity-check QETRC_QT_BINDING_PROBE and reject every skipped comparison.
private let s4HasQtBindingProbe = ProcessInfo.processInfo.environment["QETRC_QT_BINDING_PROBE"] != nil

private struct S4QtLine: Codable, Equatable {
    let direction: Int
    let startLabel: Bool
    let endLabel: Bool
    let stations: [[Int]]
}

private struct S4QtSegment: Equatable {
    let segmentIndex: Int
    let railwayIndex: Int
    /// Official PathSegAdapter: 0 empty, 1 single, 2 normal.
    let kind: Int
    let stations: [[Int]]
}

private func s4QtFixture(_ name: String) -> DiagramDocument {
    func rail(_ name: String = "线", _ stations: [String], _ directions: [Int] = []) -> Railway {
        Railway(name: name, stations: stations.enumerated().map { index, name in
            Station(name: name, kilometer: Double(index * 10), direction: directions.indices.contains(index) ? directions[index] : 3)
        })
    }
    func train(_ names: [String]) -> Train {
        Train(number: "T1", category: "", origin: "", destination: "", color: .blue,
              stops: names.enumerated().map { index, name in
                  TimetableStop(station: name, arrival: 480 + index * 10, departure: 480 + index * 10)
              })
    }
    var rails = [rail("线", ["甲", "乙", "丙", "丁"])]
    var names = ["甲", "乙", "丙"]
    var paths: [TrainPath] = []
    var limit = 3
    switch name {
    case "two-railways-same-stations":
        rails = [rail("一线", ["甲", "乙", "丙"]), rail("二线", ["甲", "乙", "丙"])]
    case "station-field-exact-first":
        rails = [rail("线", ["甲", "甲::客场", "乙"])]; names = ["甲::客场", "乙"]
    case "station-field-bare-contains":
        rails = [rail("线", ["甲", "乙"])]; names = ["甲::客场", "乙"]
    case "station-field-qualified-not-bare":
        rails = [rail("线", ["甲::客场", "乙"])]; names = ["甲", "乙"]
    case "station-field-multiple":
        rails = [rail("线", ["甲::客场", "甲", "乙"])]; names = ["甲::货场", "乙"]
    case "down-only":
        rails = [rail("线", ["甲", "乙", "丙", "丁"], [3, 1, 3, 3])]
    case "up-only-skipped":
        rails = [rail("线", ["甲", "乙", "丙", "丁"], [3, 2, 3, 3])]
    case "withdraw-first":
        rails = [rail("线", ["甲", "乙", "丙"], [3, 1, 3])]; names = ["乙", "甲", "丙"]
    case "opposite-singleway":
        rails = [rail("线", ["甲", "乙", "丙", "丁"], [3, 1, 2, 3])]; names = ["甲", "乙", "丙", "丁"]
    case "equal-mile":
        rails[0].stations[1].kilometer = 0
    case "repeat-at-start": names = ["甲", "甲", "乙", "丙"]
    case "repeat-in-middle": names = ["甲", "乙", "乙", "丙"]
    case "turnback": names = ["甲", "乙", "丙", "乙", "甲"]
    case "reverse": names = ["丁", "丙", "乙", "甲"]
    case "gap-negative", "gap-zero", "gap-one", "gap-two", "gap-three":
        names = ["甲", "外站", "丙", "丁"]
        limit = ["gap-negative": -1, "gap-zero": 0, "gap-one": 1, "gap-two": 2, "gap-three": 3][name]!
    case "empty-table": names = []
    case "single-table": names = ["甲"]
    case "two-explicit-paths":
        rails = [rail("一线", ["甲", "乙", "丙"]), rail("二线", ["甲", "乙", "丙"])]
        paths = rails.enumerated().map { index, railway in
            TrainPath(name: "径路\(index)", note: "", startStation: "甲",
                      segments: [.init(railwayName: railway.name, endStation: "丙", direction: 0)], trainNumbers: ["T1"], valid: true)
        }
    case "invalid-path-no-auto":
        paths = [TrainPath(name: "坏径路", note: "", startStation: "甲",
                           segments: [.init(railwayName: "不存在", endStation: "丙")], trainNumbers: ["T1"], valid: true)]
    case "path-direction-normalized":
        paths = [TrainPath(name: "方向应校正", note: "", startStation: "甲",
                           segments: [.init(railwayName: "线", endStation: "丙", direction: 1, mileage: 999)], trainNumbers: ["T1"], valid: false)]
    case "path-shared-transfer":
        rails = [rail("一线", ["甲", "乙"]), rail("二线", ["乙", "丙"])]
        paths = [TrainPath(name: "换线", note: "", startStation: "甲", segments: [
            .init(railwayName: "一线", endStation: "乙"), .init(railwayName: "二线", endStation: "丙")], trainNumbers: ["T1"], valid: true)]
    case "path-single-segment-cursor":
        names = ["乙", "丙"]
        paths = [TrainPath(name: "单站后继续", note: "", startStation: "甲", segments: [
            .init(railwayName: "线", endStation: "乙"), .init(railwayName: "线", endStation: "丙")], trainNumbers: ["T1"], valid: true)]
    case "path-empty-segment":
        rails = [rail("一线", ["甲", "乙"]), rail("二线", ["乙", "丙"]), rail("三线", ["丙", "丁"])]
        names = ["丙", "丁"]
        paths = [TrainPath(name: "空段", note: "", startStation: "甲", segments: [
            .init(railwayName: "一线", endStation: "乙"), .init(railwayName: "二线", endStation: "丙"),
            .init(railwayName: "三线", endStation: "丁")], trainNumbers: ["T1"], valid: true)]
    case "path-empty-declaration":
        paths = [TrainPath(name: "空径路", note: "", startStation: "", trainNumbers: ["T1"], valid: true)]
    case "path-turnback":
        names = ["甲", "乙", "丙", "乙", "甲"]
        paths = [TrainPath(name: "折返径路", note: "", startStation: "甲", segments: [
            .init(railwayName: "线", endStation: "丙", direction: 0),
            .init(railwayName: "线", endStation: "甲", direction: 1)], trainNumbers: ["T1"], valid: true)]
    default: break
    }
    var document = DiagramDocument(title: name, railways: rails,
                                   pages: [DiagramPage(name: "页", railwayNames: rails.map(\.name))], trains: [train(names)], paths: paths)
    document.options.maxPassedStations = limit
    return document
}

private func s4CompareActualQt(_ label: String) throws {
    let probe = try #require(ProcessInfo.processInfo.environment["QETRC_QT_BINDING_PROBE"])
    // Both systems decode identical JSON. This intentionally exercises the Qt
    // path validation/normalization rather than using Swift's in-memory flags.
    let fixture = s4QtFixture(label)
    var raw = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(fixture)) as? [String: Any])
    // Feed original declarations to BOTH readers. In particular, do not let
    // Swift's save normalizer correct wrong valid/dir/mile before Qt sees them.
    raw["paths"] = fixture.paths.map { path -> [String: Any] in
        ["name": path.name, "note": path.note, "start_station": path.startStation,
         "trains": path.trainNumbers, "valid": path.valid,
         "segments": path.segments.map { ["rail_name": $0.railwayName, "end_station": $0.endStation,
                                            "dir": $0.direction, "mile": $0.mileage] as [String: Any] }]
    }
    let bytes = try JSONSerialization.data(withJSONObject: raw, options: [.sortedKeys])
    let document = try QETRCFileDecoder.decode(bytes, fallbackName: label)
    let request = try JSONSerialization.data(withJSONObject: ["document": JSONSerialization.jsonObject(with: bytes)])
    let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
    process.executableURL = URL(fileURLWithPath: probe)
    process.standardInput = input; process.standardOutput = output; process.standardError = errors
    try process.run()
    input.fileHandleForWriting.write(request)
    try input.fileHandleForWriting.close()
    let response = output.fileHandleForReading.readDataToEndOfFile()
    let stderr = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if let directory = ProcessInfo.processInfo.environment["QETRC_S4_BINDING_EVIDENCE"] {
        let target = URL(fileURLWithPath: directory).appendingPathComponent(label + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try request.write(to: target.appendingPathComponent("input.json"), options: .withoutOverwriting)
        try response.write(to: target.appendingPathComponent("qt-output.json"), options: .withoutOverwriting)
        try stderr.write(to: target.appendingPathComponent("qt-stderr.log"), options: .withoutOverwriting)
        try Data("\(process.terminationStatus)\n".utf8).write(to: target.appendingPathComponent("exit-code.txt"), options: .withoutOverwriting)
    }
    try #require(process.terminationStatus == 0, "\(label): Qt process failed: \(String(decoding: stderr, as: UTF8.self))")
    let root = try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
    let swiftSaved = try #require(JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document)) as? [String: Any])
    let swiftPaths = try #require(swiftSaved["paths"] as? [[String: Any]])
    let qtPaths = try #require(root["paths"] as? [[String: Any]])
    #expect(swiftPaths.count == qtPaths.count)
    for (swift, qt) in zip(swiftPaths, qtPaths) {
        let saved = try #require(qt["saved"] as? [String: Any])
        #expect(swift["valid"] as? Bool == saved["valid"] as? Bool, "\(label): actual Qt validity normalization")
        let left = try #require(swift["segments"] as? [[String: Any]])
        let right = try #require(saved["segments"] as? [[String: Any]])
        #expect(left.count == right.count)
        for (a, b) in zip(left, right) {
            #expect(a["dir"] as? Int == b["dir"] as? Int)
            #expect(a["mile"] as? Double == b["mile"] as? Double)
        }
    }
    let qtTrains = try #require(root["trains"] as? [[String: Any]])
    #expect(qtTrains.count == document.trains.count)
    let binding = TrainRailwayBinding.bind(document: document)
    for (index, train) in document.trains.enumerated() {
        let current = try #require(binding.trains[train.id])
        var swift: [Int: [S4QtLine]] = [:]
        for run in current.runs {
            let railwayIndex = try #require(document.railways.firstIndex { $0.id == run.railwayID })
            swift[railwayIndex, default: []].append(S4QtLine(direction: run.direction, startLabel: run.startLabel,
                endLabel: run.endLabel, stations: run.stops.map { [$0.timetableIndex, $0.stationIndex] }))
        }
        var qt: [Int: [S4QtLine]] = [:]
        for adapter in try #require(qtTrains[index]["adapters"] as? [[String: Any]]) {
            let railwayIndex = try #require(adapter["railway_index"] as? Int)
            for line in try #require(adapter["lines"] as? [[String: Any]]) {
                let stations = try #require(line["stations"] as? [[String: Any]])
                let pairs = try stations.map { [try #require($0["timetable_index"] as? Int), try #require($0["rail_station_index"] as? Int)] }
                qt[railwayIndex, default: []].append(S4QtLine(direction: try #require(line["direction"] as? Int),
                    startLabel: try #require(line["start_label"] as? Bool), endLabel: try #require(line["end_label"] as? Bool), stations: pairs))
            }
        }
        #expect(swift == qt, "\(label): full binding differs; Swift \(swift), Qt \(qt)")
        for adapter in try #require(qtTrains[index]["path_adapters"] as? [[String: Any]]) {
            let pathIndex = try #require(adapter["path_index"] as? Int)
            let path = document.paths[pathIndex]
            let isValid = try #require(adapter["valid"] as? Bool)
            #expect(TrainRailwayBinding.validate(path: path, railways: document.railways).isValid == isValid)
            // Invalid Qt PathAdapters expose no segments. Swift additionally
            // exposes invalid raw declarations for diagnostics; this is not a
            // claim that the invalid metadata is an official bound segment.
            guard isValid else {
                #expect(current.runs.allSatisfy { $0.pathID != path.id })
                continue
            }
            let swiftSegments = try current.segments.filter { $0.pathID == path.id }.map { segment in
                let railwayIndex = try #require(document.railways.firstIndex { $0.id == segment.railwayID })
                let kind: Int
                switch segment.state {
                case .empty: kind = 0
                case .single: kind = 1
                case .line: kind = 2
                case .invalid: kind = -1
                }
                return S4QtSegment(segmentIndex: segment.segmentIndex, railwayIndex: railwayIndex,
                    kind: kind, stations: segment.stops.map { [$0.timetableIndex, $0.stationIndex] })
            }
            let qtSegments = try (try #require(adapter["segments"] as? [[String: Any]])).map { segment in
                let kind = try #require(segment["kind"] as? Int)
                let stations: [[String: Any]]
                if kind == 2 {
                    stations = try #require((segment["line"] as? [String: Any])?["stations"] as? [[String: Any]])
                } else if kind == 1 {
                    stations = [try #require(segment["station"] as? [String: Any])]
                } else { stations = [] }
                return S4QtSegment(segmentIndex: try #require(segment["segment_index"] as? Int),
                    railwayIndex: try #require(segment["railway_index"] as? Int), kind: kind,
                    stations: try stations.map { [try #require($0["timetable_index"] as? Int), try #require($0["rail_station_index"] as? Int)] })
            }
            #expect(swiftSegments == qtSegments, "\(label): empty/single/normal segment provenance differs")
        }
    }
}

@Test(.enabled(if: s4HasQtBindingProbe), arguments: [
    "normal", "two-railways-same-stations", "station-field-exact-first", "station-field-bare-contains",
    "station-field-qualified-not-bare", "station-field-multiple", "down-only", "up-only-skipped", "withdraw-first",
    "opposite-singleway", "equal-mile", "repeat-at-start", "repeat-in-middle", "turnback", "reverse",
    "gap-negative", "gap-zero", "gap-one", "gap-two", "gap-three", "empty-table", "single-table"
])
func s4QtActualAutomaticBindings(_ fixture: String) throws {
    try s4CompareActualQt(fixture)
}

@Test(.enabled(if: s4HasQtBindingProbe), arguments: [
    "two-explicit-paths", "invalid-path-no-auto", "path-direction-normalized", "path-shared-transfer",
    "path-single-segment-cursor", "path-empty-segment", "path-empty-declaration", "path-turnback"
])
func s4QtActualExplicitBindings(_ fixture: String) throws {
    try s4CompareActualQt(fixture)
}
