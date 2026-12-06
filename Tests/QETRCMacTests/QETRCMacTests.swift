import Testing
import Foundation
import SwiftUI
import CoreFoundation
import PDFKit
@testable import QETRCMac

@Test func parsesClockTime() {
    #expect(QETRCFileDecoder.minutes("09:24:00") == 564)
    #expect(QETRCFileDecoder.minutes("invalid") == nil)
}

@Test func decodesLegacySingleLineDocument() throws {
    let json = #"""
    {"line":{"name":"测试线","stations":[{"zhanming":"甲站","licheng":0},{"zhanming":"乙站","licheng":40}]},"trains":[{"checi":["G1","",""],"type":"高速","sfz":"甲站","zdz":"乙站","shown":true,"timetable":[{"zhanming":"甲站","ddsj":"08:00:00","cfsj":"08:00:00"},{"zhanming":"乙站","ddsj":"08:30:00","cfsj":"08:30:00"}]}]}
    """#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "fallback")
    #expect(document.railway.name == "测试线")
    #expect(document.railway.stations.count == 2)
    #expect(document.trains.first?.number == "G1")
    #expect(document.trains.first?.stops.last?.arrival == 510)
}

@Test func roundTripsTrainAutoItemAndWritesDefaultForNewTrains() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["G1","",""],"autoItem":false,"timetable":[]}]}"#
    let decoded = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(decoded.trains.first?.autoItem == false)
    let encoded = try QETRCFileEncoder.encode(decoded, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    #expect((root["trains"] as? [[String: Any]])?.first?["autoItem"] as? Bool == false)

    let newTrain = Train(number: "D1", category: "动车", origin: "甲", destination: "乙", color: .blue, stops: [])
    let newDocument = DiagramDocument(title: "测试", railways: [], pages: [], trains: [newTrain])
    let newData = try QETRCFileEncoder.encode(newDocument, pretty: false)
    let newRoot = try JSONSerialization.jsonObject(with: newData) as! [String: Any]
    #expect((newRoot["trains"] as? [[String: Any]])?.first?["autoItem"] as? Bool == true)
}

@Test func roundTripsDirectionalTrainNumbersWithoutOverwritingAliases() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["G100/G101","G100","G101"],"timetable":[]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.trains.first?.number == "G100/G101")
    #expect(document.trains.first?.downNumber == "G100")
    #expect(document.trains.first?.upNumber == "G101")
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    #expect(((root["trains"] as? [[String: Any]])?.first?["checi"] as? [String]) == ["G100/G101", "G100", "G101"])
}

@Test func usesQtDirectionalAliasUnlessFullTrainNameIsConfigured() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let down = Train(number: "G1/2", downNumber: "G1", upNumber: "G2", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 500, departure: 500)])
    let up = Train(number: "G1/2", downNumber: "G1", upNumber: "G2", category: "高速", origin: "乙", destination: "甲", color: .blue, stops: [.init(station: "乙", arrival: 480, departure: 480), .init(station: "甲", arrival: 500, departure: 500)])
    let directional = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(directional.displayTrainName(for: down) == "G1")
    #expect(directional.displayTrainName(for: up) == "G2")
    let full = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showFullTrainName: true)
    #expect(full.displayTrainName(for: down) == "G1/2")
}

@Test func findsStationAndIntervalHeadwayConflicts() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let first = Train(number: "A1", category: "客", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let second = Train(number: "A2", category: "客", origin: "甲", destination: "乙", color: .red,
                       stops: [.init(station: "甲", arrival: 481, departure: 481), .init(station: "乙", arrival: 511, departure: 511)])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "默认", railwayNames: ["测试"])], trains: [first, second])
    let conflicts = DiagramAnalysis.conflicts(in: document)
    #expect(conflicts.contains { $0.kind == .station && $0.location == "甲" })
    #expect(conflicts.contains { $0.kind == .interval && $0.location == "甲→乙" })
}

@Test func comparesTimetables() {
    let original = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 100), .init(station: "乙", arrival: 120, departure: 120)])
    let changed = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 100), .init(station: "乙", arrival: 125, departure: 125)])
    let current = DiagramDocument(title: "当前", railways: [], pages: [], trains: [changed, .init(number: "D1", category: "", origin: "", destination: "", color: .red, stops: [])])
    let reference = DiagramDocument(title: "对照", railways: [], pages: [], trains: [original, .init(number: "K1", category: "", origin: "", destination: "", color: .green, stops: [])])
    let diff = DiagramComparison.compare(current: current, reference: reference)
    #expect(diff.contains { $0.train == "G1" && $0.kind == .changed })
    #expect(diff.contains { $0.train == "D1" && $0.kind == .added })
    #expect(diff.contains { $0.train == "K1" && $0.kind == .removed })
}

@Test func parsesRoutingTextAndMarksVirtualEntries() {
    let entries = RoutingTextParser.parse("G1 → X2, D3", knownTrainNumbers: ["G1", "D3"])
    #expect(entries.map(\.trainNumber) == ["G1", "X2", "D3"])
    #expect(entries.map(\.virtual) == [false, true, false])
    #expect(entries.map(\.link) == [true, true, false])
}

@Test func exportsAndImportsTimetableCSV() throws {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    var document = DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "默认", railwayNames: ["测试"])], trains: [train])
    let csv = try CSVExchange.timetableCSV(for: document.trains)
    document.trains = []
    #expect(try CSVExchange.importTimetable(csv, into: &document) == 1)
    #expect(document.trains.count == 1)
    #expect(document.trains.first?.stops.count == 2)
}

@Test func timetableCSVPreservesSecondsAndSameMinuteEvents() throws {
    let stop = TimetableStop(station: "甲", arrival: 480, departure: 480,
                             arrivalSecond: 7, departureSecond: 59, business: true)
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [stop])
    let csv = try CSVExchange.timetableCSV(for: [train])
    #expect(csv.contains("08:00:07,08:00:59"))
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [])
    #expect(try CSVExchange.importTimetable(csv, into: &document) == 1)
    #expect(document.trains[0].stops[0].arrivalSecond == 7)
    #expect(document.trains[0].stops[0].departureSecond == 59)
    let events = try CSVExchange.eventCSV(for: [train])
    #expect(events.contains("到达,08:00:07"))
    #expect(events.contains("出发,08:00:59"))
}

@Test func importsHeaderlessQtTimetableCSVByAppending() throws {
    let existing = Train(number: "G1", category: "高速", origin: "旧始发", destination: "旧终到",
                         color: .blue, stops: [.init(station: "原站", arrival: 420, departure: 421)])
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [existing])
    let csv = "\u{FEFF}G1,甲,08:00:07,08:01:59,2,待避,新始发,新终到\nG2,乙,09:00,09:02\nG1,丙,10:00,10:01,,,,,多余列\n错误行"
    #expect(try CSVExchange.importTimetable(csv, into: &document) == 2)
    #expect(document.trains.count == 2)
    #expect(document.trains[0].stops.map(\.station) == ["原站", "甲", "丙"])
    #expect(document.trains[0].stops[1].arrivalSecond == 7)
    #expect(document.trains[0].stops[1].departureSecond == 59)
    #expect(document.trains[0].stops[1].track == "2" && document.trains[0].stops[1].note == "待避")
    #expect(document.trains[0].origin == "新始发" && document.trains[0].destination == "新终到")
    #expect(document.trains[1].number == "G2" && document.trains[1].stops.count == 1)
}

@Test func rejectsQtTimetableCSVWithoutValidRows() {
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [])
    do {
        _ = try CSVExchange.importTimetable("G1,甲,错误,08:00", into: &document)
        Issue.record("无有效时刻不应算作导入成功")
    } catch CSVExchange.CSVError.noValidRows { }
      catch { Issue.record("应返回无有效数据错误：\(error)") }
    #expect(document.trains.isEmpty)
}

@Test func rejectsHeaderedTimetableCSVWithoutValidTimes() {
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [])
    do {
        _ = try CSVExchange.importTimetable("\u{FEFF}车次,车站,到达,出发\nG1,甲,错误,08:00", into: &document)
        Issue.record("无有效时刻不应算作导入成功")
    } catch CSVExchange.CSVError.noValidRows { }
      catch { Issue.record("应返回无有效数据错误：\(error)") }
    #expect(document.trains.isEmpty)
}

@Test func exportsAndImportsTrainInfoCSV() throws {
    var train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, visible: false, stops: [])
    train.tags = ["重点", "夜班"]
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [train])
    document.trains = []
    #expect(try CSVExchange.importTrainInfo(CSVExchange.trainInfoCSV(for: [train]), into: &document) == 1)
    #expect(document.trains.first?.visible == false)
    #expect(document.trains.first?.tags == ["重点", "夜班"])
    #expect(Set(document.tagDefinitions.map(\.name)) == Set(["重点", "夜班"]))
}

@Test func importsHeaderlessQtTrainInfoCSVWithoutLosingTimetable() throws {
    let existing = Train(number: "G1", category: "高速", origin: "旧始发", destination: "旧终到",
                         color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 481)])
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [existing])
    let csv = "\u{FEFF}G1,新始发,,动车\nG1,重复行,重复终到,货运\nG2,乙,丙,快速\nG3,,,"
    #expect(try CSVExchange.importTrainInfo(csv, into: &document) == 3)
    #expect(document.trains[0].origin == "新始发")
    #expect(document.trains[0].destination == "旧终到")
    #expect(document.trains[0].category == "动车")
    #expect(document.trains[0].stops.count == 1)
    #expect(document.trains[1].number == "G2" && document.trains[1].category == "快速")
    #expect(document.trains[2].number == "G3" && document.trains[2].stops.isEmpty)
}

@Test func decodesLegacyCircuitAsRouting() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"circuits":[{"name":"G1-G2","model":"CRH","owner":"局","note":"夜间交路","order":[{"checi":"G1","link":true,"virtual":false},{"checi":"G2","link":false,"virtual":false}]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.routings.count == 1)
    #expect(document.routings[0].entries.map(\.trainNumber) == ["G1", "G2"])
    let encoded = try QETRCFileEncoder.encode(document)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    #expect((root["circuits"] as? [[String: Any]])?.count == 1)
}

@Test func preservesUnknownPayloadAndMultipleRailwaysOnSave() throws {
    let json = ##"{"custom_setting":{"keep":true},"line":{"name":"甲线","stations":[]},"lines":[{"name":"乙线","stations":[]}],"pages":[{"name":"双线图","railways":["甲线","乙线"],"config":{"start_hour":5,"end_hour":23,"grid_color":"#abcdef"}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    #expect((root["custom_setting"] as? [String: Bool])?["keep"] == true)
    #expect((root["lines"] as? [[String: Any]])?.count == 1)
    #expect((root["pages"] as? [[String: Any]])?.first?["name"] as? String == "双线图")
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(config?["grid_color"] as? String == "#abcdef")
}

@Test @MainActor func roundTripsAndCopiesDiagramPageNote() throws {
    let json = ##"{"line":{"name":"甲线","stations":[]},"pages":[{"name":"日图","note":"客运高峰方案","railways":["甲线"],"config":{"start_hour":6,"end_hour":22}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages.first?.note == "客运高峰方案")
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    #expect((root["pages"] as? [[String: Any]])?.first?["note"] as? String == "客运高峰方案")

    let workspace = DiagramWorkspace(document: document)
    workspace.duplicateActivePage()
    #expect(workspace.document.pages.last?.note == "客运高峰方案")
}

@Test @MainActor func updatesPageMetadataThroughStoreWithUndo() {
    let page = DiagramPage(name: "原页面", railwayNames: ["甲线"])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [Railway(name: "甲线", stations: [])], pages: [page], trains: []))
    workspace.updateActivePage(name: "高峰图", note: "晚间加开", startHour: 6, endHour: 22, defaultGridWidth: 1.4, boldGridWidth: 3.2, validWidth: 7, floatingLinkLine: false, baseLinkHeight: 8, stepLinkHeight: 6, trainNameMarkStyle: 1, secondRoundOption: 1)
    #expect(workspace.activePage.name == "高峰图")
    #expect(workspace.activePage.note == "晚间加开")
    #expect(workspace.activePage.startHour == 6)
    #expect(workspace.activePage.endHour == 22)
    #expect(workspace.activePage.defaultGridWidth == 1.4 && workspace.activePage.boldGridWidth == 3.2)
    #expect(workspace.activePage.validWidth == 7)
    #expect(workspace.activePage.trainNameMarkStyle == 1)
    #expect(!workspace.activePage.floatingLinkLine && workspace.activePage.baseLinkHeight == 8 && workspace.activePage.stepLinkHeight == 6)
    #expect(workspace.activePage.secondRoundOption == 1)
    #expect(workspace.isDirty)
    workspace.undo()
    #expect(workspace.activePage.name == "原页面")
    #expect(workspace.activePage.defaultGridWidth == 1 && workspace.activePage.boldGridWidth == 2.5)
    #expect(workspace.activePage.validWidth == 3)
    #expect(workspace.activePage.trainNameMarkStyle == 0)
    #expect(workspace.activePage.floatingLinkLine && workspace.activePage.baseLinkHeight == 5 && workspace.activePage.stepLinkHeight == 5)
    #expect(workspace.activePage.secondRoundOption == 0)
    #expect(workspace.activePage.note.isEmpty)
    workspace.updateActivePage(secondsPerPixel: 30)
    #expect(workspace.activePage.secondsPerPixel == 30)
    workspace.undo()
    #expect(workspace.activePage.secondsPerPixel == 25)
    workspace.updateActivePage(pixelsPerKilometer: 7.5)
    #expect(workspace.activePage.pixelsPerKilometer == 7.5)
    workspace.undo()
    #expect(workspace.activePage.pixelsPerKilometer == 4)
}

@Test @MainActor func renamesTrainThroughStoreAndKeepsReferencesConsistent() {
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [])
    let routing = TrainRouting(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false)])
    let path = TrainPath(name: "径路", note: "", trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [Railway(name: "线", stations: [])], pages: [DiagramPage(name: "图", railwayNames: ["线"])], trains: [train], routings: [routing], paths: [path])
    let workspace = DiagramWorkspace(document: document)
    workspace.updateTrainPresentation(id: train.id, number: "G2", category: "动车")
    #expect(workspace.document.trains[0].number == "G2")
    #expect(workspace.document.trains[0].category == "动车")
    #expect(workspace.document.routings[0].entries[0].trainNumber == "G2")
    #expect(workspace.document.paths[0].trainNumbers == ["G2"])
    #expect(workspace.isDirty)
    workspace.undo()
    #expect(workspace.document.trains[0].number == "G1")
    #expect(workspace.document.routings[0].entries[0].trainNumber == "G1")
    #expect(workspace.document.paths[0].trainNumbers == ["G1"])
}

@Test @MainActor func changesAllTrainVisibilityThroughStoreWithUndo() {
    let first = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, visible: true, stops: [])
    let second = Train(number: "G2", category: "高速", origin: "甲", destination: "乙", color: .red, visible: false, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.setAllTrainVisibility(false)
    #expect(workspace.document.trains.allSatisfy { !$0.visible })
    #expect(workspace.isDirty)
    workspace.undo()
    #expect(workspace.document.trains[0].visible)
    #expect(!workspace.document.trains[1].visible)
}

@Test @MainActor func updatesTimetableStopThroughStoreAndSynchronizesTerminals() {
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.updateStop(in: train.id, at: 0, to: .init(station: "始发", arrival: 470, departure: 472, business: true, track: "1", note: "提前开"))
    #expect(workspace.document.trains[0].origin == "始发")
    #expect(workspace.document.trains[0].stops[0].departure == 472)
    #expect(workspace.document.trains[0].stops[0].track == "1")
    #expect(workspace.isDirty)
    workspace.undo()
    #expect(workspace.document.trains[0].origin == "甲")
    #expect(workspace.document.trains[0].stops[0].departure == 480)
}

@Test @MainActor func updatesForbidThroughStoreWithUndo() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], forbids: [.init(name: "维修", from: "甲", to: "乙", start: 60, end: 120)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "图", railwayNames: ["线"])], trains: []))
    let original = workspace.activeRailway.forbids[0]
    workspace.updateForbid(at: 0, to: .init(name: "施工", from: "乙", to: "甲", start: 90, end: 150))
    #expect(workspace.activeRailway.forbids[0].name == "施工")
    #expect(workspace.activeRailway.forbids[0].start == 90)
    #expect(workspace.isDirty)
    workspace.undo()
    #expect(workspace.activeRailway.forbids[0] == original)
}

@Test @MainActor func updatesStationMetadataThroughStoreWithUndo() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "图", railwayNames: ["线"])], trains: []))
    workspace.updateStation(at: 0, kilometer: 12.5, tracks: ["1", "2"], passenger: false, freight: true, direction: 2, level: 3, counter: 99.2, visible: false, prevSingle: true)
    let station = workspace.activeRailway.stations[0]
    #expect(station.kilometer == 12.5 && station.tracks == ["1", "2"])
    #expect(station.passenger == false && station.freight == true && station.direction == 2)
    #expect(station.level == 3 && station.counter == 99.2 && station.visible == false && station.prevSingle == true)
    workspace.undo()
    #expect(workspace.activeRailway.stations[0].kilometer == 0)
    #expect(workspace.activeRailway.stations[0].tracks.isEmpty)
}

@Test @MainActor func updatesPathAndRoutingMetadataThroughStoreWithUndo() {
    let path = TrainPath(name: "原径路", note: "", startStation: "甲", segments: [.init(railwayName: "线", endStation: "乙", mileage: 10)], rulers: [.init(name: "原标尺", rulerNames: ["尺"])], trainNumbers: [], valid: true)
    let routing = TrainRouting(name: "原交路", model: "旧型", owner: "甲局", note: "", entries: [])
    let document = DiagramDocument(title: "测试", railways: [Railway(name: "线", stations: [])], pages: [.init(name: "图", railwayNames: ["线"])], trains: [], routings: [routing], paths: [path])
    let workspace = DiagramWorkspace(document: document)
    workspace.updateRoutingMetadata(at: 0, name: "新交路", model: "新型")
    workspace.updatePathMetadata(at: 0, name: "新径路", startStation: "丙", valid: false)
    workspace.updatePathSegment(pathIndex: 0, segmentIndex: 0, endStation: "丁", mileage: 20)
    workspace.updatePathRuler(pathIndex: 0, rulerIndex: 0, name: "新标尺", segmentIndex: 0, rulerName: "快尺")
    #expect(workspace.document.routings[0].name == "新交路")
    #expect(workspace.document.paths[0].name == "新径路" && !workspace.document.paths[0].valid)
    #expect(workspace.document.paths[0].segments[0].endStation == "丁" && workspace.document.paths[0].segments[0].mileage == 20)
    #expect(workspace.document.paths[0].rulers[0].name == "新标尺" && workspace.document.paths[0].rulers[0].rulerNames == ["快尺"])
    workspace.undo()
    #expect(workspace.document.paths[0].rulers[0].name == "原标尺")
}

@Test func validatesMileageAndUnknownStation() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 10), .init(name: "乙", kilometer: 5)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "丙", arrival: 20, departure: 20)])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    #expect(DiagramAnalysis.validate(document).contains { $0.severity == .error })
    #expect(DiagramAnalysis.validate(document).contains { $0.message.contains("未在线路") })
}

@Test func validatesPathReferences() {
    let railway = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let path = TrainPath(name: "错误径路", note: "", startStation: "甲", segments: [.init(railwayName: "不存在", endStation: "乙")], trainNumbers: [], valid: false)
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [], paths: [path])
    #expect(DiagramAnalysis.validate(document).contains { $0.subject == "错误径路" && $0.severity == .error })
}

@Test func decodesAndEncodesForbidWindows() throws {
    let json = #"{"line":{"name":"测试","stations":[{"zhanming":"甲","licheng":0},{"zhanming":"乙","licheng":10}],"forbid":{"nodes":[{"fazhan":"甲","daozhan":"乙","begin":"01:00","end":"02:00"}]}}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.railway.forbids.first?.start == 60)
    let encoded = try QETRCFileEncoder.encode(document)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let line = root["line"] as! [String: Any]
    #expect(((line["forbid"] as? [String: Any])?["nodes"] as? [[String: Any]])?.count == 1)
}

@Test func roundTripsForbidDisplaySettingsIncludingEmptySets() throws {
    let json = #"{"line":{"name":"测试","stations":[],"forbid":{"different":false,"downShow":true,"upShow":false,"nodes":[]},"forbid2":{"different":true,"downShow":false,"upShow":true,"nodes":[]}}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.railway.forbidSettings["综合维修"] == ForbidDisplaySettings(different: false, downShow: true, upShow: false))
    #expect(document.railway.forbidSettings["综合施工"] == ForbidDisplaySettings(different: true, downShow: false, upShow: true))
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let line = root["line"] as! [String: Any]
    let first = line["forbid"] as! [String: Any]
    let second = line["forbid2"] as! [String: Any]
    #expect(first["different"] as? Bool == false && first["downShow"] as? Bool == true && first["upShow"] as? Bool == false)
    #expect(second["different"] as? Bool == true && second["downShow"] as? Bool == false && second["upShow"] as? Bool == true)
}

@Test @MainActor func roundTripsDiagramOptionsAndUsesConfiguredPeriodForMidnight() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"options":{"max_passed_stations":7,"period_hours":48}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.options.maxPassedStations == 7)
    #expect(document.options.periodHours == 48)
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let options = root["options"] as! [String: Any]
    #expect(options["max_passed_stations"] as? Int == 7 && options["period_hours"] as? Int == 48)

    let stops = DiagramAnalysis.normalised([.init(station: "甲", arrival: 2_800, departure: 2_800), .init(station: "乙", arrival: 100, departure: 100)], periodHours: document.options.periodHours)
    #expect(stops[1].arrival == 2_980)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateOptions(maxPassedStations: 4, periodHours: 36)
    #expect(workspace.document.options.maxPassedStations == 4 && workspace.document.options.periodHours == 36)
    workspace.undo()
    #expect(workspace.document.options.maxPassedStations == 7 && workspace.document.options.periodHours == 48)
    workspace.updateOptions(maxPassedStations: -1)
    #expect(workspace.document.options.maxPassedStations == -1)
}

@Test func keepsExplicitZeroPageSettingsAndOptionsDistinctFromMissingDefaults() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"pages":[{"name":"零值","railways":["测试"],"config":{"seconds_per_pix":0,"pixels_per_km":0,"seconds_per_pix_y":0,"minutes_per_vertical_line":0,"minutes_per_vertical_second":0,"minutes_per_vertical_bold":0,"default_grid_width":0,"bold_grid_width":0}},{"name":"缺省","railways":["测试"],"config":{}}],"options":{"max_passed_stations":0,"period_hours":0}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let zero = document.pages[0]
    #expect(zero.secondsPerPixel == 0 && zero.pixelsPerKilometer == 0 && zero.secondsPerPixelY == 0)
    #expect(zero.minutesPerVerticalLine == 0 && zero.minutesPerVerticalSecond == 0 && zero.minutesPerVerticalBold == 0)
    #expect(zero.defaultGridWidth == 0 && zero.boldGridWidth == 0)
    let missing = document.pages[1]
    #expect(missing.secondsPerPixel == 25 && missing.pixelsPerKilometer == 4 && missing.secondsPerPixelY == 12)
    #expect(missing.minutesPerVerticalLine == 10 && missing.minutesPerVerticalSecond == 30 && missing.minutesPerVerticalBold == 60)
    #expect(missing.defaultGridWidth == 1 && missing.boldGridWidth == 2.5)
    #expect(document.options.maxPassedStations == 0 && document.options.periodHours == 0)

    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let roundTrip = try QETRCFileDecoder.decode(encoded, fallbackName: "测试")
    #expect(roundTrip.pages[0].pixelsPerKilometer == 0 && roundTrip.pages[0].defaultGridWidth == 0)
    #expect(roundTrip.options.maxPassedStations == 0 && roundTrip.options.periodHours == 0)

    let missingOptions = try QETRCFileDecoder.decode(Data(#"{"line":{"name":"测试","stations":[]},"options":{}}"#.utf8), fallbackName: "测试")
    #expect(missingOptions.options.maxPassedStations == 3 && missingOptions.options.periodHours == 24)
}

@Test func detectsTrainCrossingForbidWindow() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], forbids: [.init(name: "维修", from: "甲", to: "乙", start: 100, end: 160)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 90, departure: 110), .init(station: "乙", arrival: 150, departure: 150)])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    #expect(DiagramAnalysis.conflicts(in: document).contains { $0.kind == .forbid })
}

@Test func generatesTimetableFromRuler() {
    let ruler = Ruler(name: "标准", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 120), .init(from: "乙", to: "丙", runtime: 900, startAllowance: 0, stopAllowance: 0)])
    var train = Train(number: "G1", category: "高速", origin: "甲", destination: "", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480)])
    RulerScheduler.apply(ruler: ruler, to: &train)
    #expect(train.stops.map(\.station) == ["甲", "乙", "丙"])
    #expect(train.stops[1].arrival == 490 && train.stops[2].arrival == 507)
}

@Test func synthesizesMedianRulerFromTrains() throws {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let fast = Train(number: "A", category: "", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 10)])
    let slow = Train(number: "B", category: "", origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 14, departure: 14)])
    let ruler = try RulerSynthesis.synthesize(name: "综合", railway: railway, trains: [fast, slow])
    // S5 official mode default: smaller tied mode 600, both attachments 120.
    #expect(ruler.intervals[0].runtime == 360)
    #expect(ruler.intervals[0].startAllowance == 120 && ruler.intervals[0].stopAllowance == 120)
}

@Test func generatesRulerFromSpeedAndMileage() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 30)])
    let ruler = RulerSynthesis.fromSpeed(name: "120", railway: railway, speedKPH: 120, startAllowance: 20, stopAllowance: 30)
    #expect(ruler.intervals.count == 1)
    #expect(ruler.intervals[0].runtime == 900 && ruler.intervals[0].startAllowance == 20 && ruler.intervals[0].stopAllowance == 30)
}

@Test func findsShortestRouteAcrossRailways() {
    let first = Railway(name: "甲线", stations: [.init(name: "A", kilometer: 0), .init(name: "B", kilometer: 10), .init(name: "C", kilometer: 20)])
    let second = Railway(name: "乙线", stations: [.init(name: "B", kilometer: 0), .init(name: "D", kilometer: 5)])
    let route = RailNetwork.shortestRoute(from: "A", to: "D", railways: [first, second])
    #expect(route?.stations == ["A", "B", "D"])
    #expect(route?.distance == 15)
}

@Test func writesNewPathAndRouting() throws {
    let railway = Railway(name: "测试", stations: [])
    let routing = TrainRouting(name: "交路", model: "EMU", owner: "局", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false)])
    let path = TrainPath(name: "径路", note: "A → B", trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [], routings: [routing], paths: [path])
    let encoded = try QETRCFileEncoder.encode(document)
    let restored = try QETRCFileDecoder.decode(encoded, fallbackName: "测试")
    #expect(restored.routings.first?.entries.first?.trainNumber == "G1")
    #expect(restored.paths.first?.name == "径路")
}

@Test func preservesTypedPathSegmentsAndRulers() throws {
    let railway = Railway(name: "甲线", stations: [])
    let path = TrainPath(name: "跨线径路", note: "", startStation: "甲", segments: [
        .init(railwayName: "甲线", endStation: "乙", direction: 0, mileage: 38.5)
    ], rulers: [.init(name: "快速标尺", rulerNames: ["基准"])], trainNumbers: ["G1"], valid: true)
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [], paths: [path])
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document), fallbackName: "测试")
    #expect(restored.paths.first?.startStation == "甲")
    #expect(restored.paths.first?.segments.first?.endStation == "乙")
    #expect(restored.paths.first?.segments.first?.mileage == 38.5)
    #expect(restored.paths.first?.rulers.first?.rulerNames == ["基准"])
}

@Test func normalizesMalformedPathRulerSegments() throws {
    let json = #"{"line":{"name":"甲线","stations":[]},"paths":[{"name":"径路","start_station":"甲","segments":[{"rail_name":"甲线","end_station":"乙","dir":0,"mile":1}],"rulers":[{"name":"标尺","segments":[]}]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.paths.first?.rulers.first?.rulerNames == [""])
}

@Test func countsIntervalTrafficByCategory() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let g = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 10)])
    let k = Train(number: "K1", category: "快速", origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 20, departure: 20), .init(station: "乙", arrival: 30, departure: 30)])
    let count = DiagramAnalysis.intervalCounts(on: railway, trains: [g, k]).first
    #expect(count?.total == 2 && count?.byCategory["高速"] == 1)
    #expect(CSVExchange.intervalCountCSV(for: railway, trains: [g, k]).contains("甲,乙,2"))
    #expect(DiagramAnalysis.sectionEvents(on: railway, trains: [g, k], at: 5).count == 2)
    #expect(DiagramAnalysis.stationEvents(on: railway, trains: [g], station: "甲").first?.kind == "到达")
}

@Test func countsTrainThroughUnlistedIntermediateStations() throws {
    let railway = Railway(name: "测试", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10),
        .init(name: "丙", kilometer: 20)
    ])
    let train = Train(number: "G1", category: "高速", passenger: 1, origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "丙", arrival: 500, departure: 500)])
    let counts = DiagramAnalysis.intervalCounts(on: railway, trains: [train])
    #expect(counts.map(\.total) == [1, 1, 0, 0])
    #expect(DiagramAnalysis.traversedIntervals(on: railway, stops: train.stops).map { "\($0.from)→\($0.to)" } == ["甲→乙", "乙→丙"])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.intervalBarRows().map(\.passenger) == [1, 1])
    var hidden = train
    hidden.visible = false
    #expect(DiagramAnalysis.intervalCounts(on: railway, trains: [hidden]).map(\.total) == [1, 1, 0, 0])
    let filteredRenderer = DiagramRenderer(railways: [railway], trains: [hidden], paths: [], selectedTrainID: nil,
                                           scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                           secondsPerPixel: 25, periodHours: 24, hiddenCategories: ["高速"])
    #expect(filteredRenderer.intervalBarRows().map(\.passenger) == [1, 1])
}

@Test func queriesQtIntervalPairsOnlyAtRecordedTimetableStations() throws {
    let railway = Railway(name: "测试线", stations: [
        .init(name: "甲", kilometer: 0, passenger: true),
        .init(name: "乙", kilometer: 10, passenger: false),
        .init(name: "丙", kilometer: 20, passenger: true)
    ])
    let through = Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue,
                        stops: [.init(station: "甲", arrival: 480, departure: 480, business: true),
                                .init(station: "丙", arrival: 500, departure: 500, business: true)])
    let local = Train(number: "K2", category: "快速", origin: "甲", destination: "丙", color: .red,
                      stops: [.init(station: "甲", arrival: 510, departure: 510, business: true),
                              .init(station: "乙", arrival: 520, departure: 522, business: false),
                              .init(station: "丙", arrival: 532, departure: 532, business: true)])
    let source = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                    centerStation: "甲", asSource: true)
    #expect(source.map(\.total) == [0, 1, 2])
    #expect(source[1].trainNumbers == ["K2"])
    #expect(source[2].startCount == 2 && source[2].endCount == 2 && source[2].startEndCount == 2)
    let drain = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                   centerStation: "丙", asSource: false)
    #expect(drain.map(\.total) == [2, 1, 0])
    let business = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                      centerStation: "甲", asSource: true, businessOnly: true)
    #expect(business.map(\.total) == [0, 0, 2])
    let passengerStations = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                               centerStation: "甲", asSource: true,
                                                               passengerStationsOnly: true)
    #expect(passengerStations.map(\.total) == [0, 0, 2])
    let strictBinding = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                           centerStation: "甲", asSource: true,
                                                           maxPassedStations: 0)
    #expect(strictBinding.map(\.total) == [0, 1, 1])
    let category = DiagramAnalysis.intervalPairCounts(on: railway, trains: [through, local],
                                                      centerStation: "甲", asSource: true, category: "高速")
    #expect(category.map(\.total) == [0, 0, 1])
}

@Test func intervalPairDetailsPreserveCrossMidnightTimingAndExport() throws {
    let railway = Railway(name: "夜线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "N3", category: "普速", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 1430, departure: 1430),
                              .init(station: "乙", arrival: 10, departure: 10)])
    let rows = DiagramAnalysis.intervalPairCounts(on: railway, trains: [train],
                                                  centerStation: "甲", asSource: true)
    let detail = try #require(rows[1].trains.first)
    #expect(detail.departure == 1430 && detail.arrival == 1450 && detail.dayOffset == 1)
    #expect(detail.isStarting && detail.isTerminal)
    let csv = CSVExchange.intervalPairCountCSV(rows, centerStation: "甲", asSource: true)
    #expect(csv.contains("发站,到站,车次数,始发数,终到数,始发终到数,车次"))
    #expect(csv.contains("甲,乙,1,1,1,1,N3"))
}

@Test func calculatesRoutingMileage() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 30)])
    let train = Train(number: "G1", category: "", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 10), .init(station: "丙", arrival: 30, departure: 30)])
    let routing = TrainRouting(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false)])
    #expect(RoutingMetrics.mileageRows(for: routing, trains: [train], railways: [railway]).first?.distance == 30)
}

@Test func calculatesTrainIntervalMetrics() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 30)])
    let train = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 102), .init(station: "乙", arrival: 122, departure: 122)])
    let metric = TrainMetrics.intervals(for: train, railways: [railway]).first
    #expect(metric?.runtime == 20 && metric?.distance == 30 && metric?.speed == 90)
}

@Test func exchangesRulerAndForbidCSV() throws {
    let ruler = Ruler(name: "标准", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 60, stopAllowance: 30)])
    let importedRuler = try CSVExchange.importRuler(CSVExchange.rulerCSV(for: ruler), name: "导入")
    #expect(importedRuler.intervals.first?.runtime == 600)
    let forbids = [ForbidWindow(name: "维修", from: "甲", to: "乙", start: 60, end: 120)]
    #expect(try CSVExchange.importForbids(CSVExchange.forbidCSV(for: forbids), name: "维修").first?.end == 120)
}

@Test func restoresDocumentHistory() {
    let first = DiagramDocument(title: "第一版", railways: [], pages: [], trains: [])
    let second = DiagramDocument(title: "第二版", railways: [], pages: [], trains: [])
    let history = DocumentHistory()
    history.record(first)
    #expect(history.undo(current: second)?.title == "第一版")
    #expect(history.redo(current: first)?.title == "第二版")
}

@Test func persistsTrainTags() throws {
    var train = Train(number: "G1", category: "", origin: "", destination: "", color: .blue, stops: [])
    train.tags = ["重点", "夜班"]
    let document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [train])
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document), fallbackName: "测试")
    #expect(restored.trains.first?.tags == ["重点", "夜班"])
    #expect(Set(restored.tagDefinitions.map(\.name)) == Set(["重点", "夜班"]))
}

@Test func preservesQtTagDirectoryAndNotes() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"tag_manager":{"tags":[{"name":"重点","note":"节假日增开","custom":7},{"name":"未使用","note":"备用"}]},"trains":[{"checi":["G1"],"tags":["重点","临时"],"timetable":[]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(Set(document.tagDefinitions.map(\.name)) == Set(["重点", "未使用", "临时"]))
    #expect(document.tagDefinitions.first(where: { $0.name == "重点" })?.note == "节假日增开")
    let root = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document, pretty: false)) as! [String: Any]
    let manager = root["tag_manager"] as! [String: Any]
    let definitions = manager["tags"] as! [[String: Any]]
    #expect(definitions.first(where: { $0["name"] as? String == "重点" })?["custom"] as? Int == 7)
    #expect(definitions.first(where: { $0["name"] as? String == "未使用" })?["note"] as? String == "备用")
}

@Test @MainActor func managesTagDirectoryWithTrainReferences() throws {
    let train = Train(number: "G1", category: "高速", origin: "", destination: "", color: .blue, stops: [], tags: ["重点"])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.createTagDefinition("备用")
    workspace.setTagNote("备用", note: "活动日")
    workspace.activeTags = ["重点"]
    workspace.renameTagDefinition("重点", to: "优先")
    #expect(workspace.document.trains[0].tags == ["优先"])
    #expect(workspace.activeTags == ["优先"])
    workspace.deleteTagDefinition("优先")
    #expect(workspace.document.trains[0].tags.isEmpty)
    #expect(workspace.trainTags == ["备用"])
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(workspace.document), fallbackName: "测试")
    #expect(restored.tagDefinitions.first?.note == "活动日")
    workspace.undo()
    #expect(workspace.document.trains[0].tags == ["优先"])
}

@Test func roundTripsQtSavedTrainFilters() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"filters":[{"name":"优先车次","note":"活动日","useType":true,"types":["高速"],"useInclude":true,"includes":["^D"],"useExclude":true,"excludes":["临客"],"useRouting":true,"routings":["交路甲"],"selNullRouting":false,"useStarting":true,"startings":["北京"],"useTerminal":false,"terminals":[],"useIncludeTag":true,"include_tags":["重点"],"useExcludeTag":true,"exclude_tags":["停运"],"passengerType":1,"showOnly":false,"useInverse":false,"extra":19}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.savedFilters.count == 1)
    let filter = document.savedFilters[0]
    #expect(filter.name == "优先车次" && filter.includeTags == ["重点"] && filter.startings == ["北京"])
    let root = try JSONSerialization.jsonObject(with: QETRCFileEncoder.encode(document, pretty: false)) as! [String: Any]
    let saved = (root["filters"] as! [[String: Any]])[0]
    #expect(saved["extra"] as? Int == 19)
    #expect(saved["useIncludeTag"] as? Bool == true)
}

@Test @MainActor func appliesQtStyleSavedFilterAndRestoresVisibility() {
    let first = Train(number: "G1", category: "高速", origin: "北京", destination: "上海", color: .blue,
                      stops: [], tags: ["重点"])
    let second = Train(number: "D2", category: "动车", origin: "天津", destination: "上海", color: .red,
                       stops: [], tags: ["普通"])
    let third = Train(number: "K3", category: "快速", origin: "北京", destination: "南京", color: .green,
                      stops: [], tags: ["停运"])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second, third]))
    var filter = SavedTrainFilter(name: "优先")
    filter.useType = true; filter.types = ["高速"]
    filter.useStarting = true; filter.startings = ["^北京$"]
    filter.useIncludeTag = true; filter.includeTags = ["重点"]
    filter.useExcludeTag = true; filter.excludeTags = ["停运"]
    filter.useInclude = true; filter.includes = ["^D2$"]
    workspace.saveTrainFilter(filter)
    workspace.applyTrainFilter(filter)
    #expect(workspace.document.trains.map(\.visible) == [true, true, false])
    workspace.undo()
    #expect(workspace.document.trains.map(\.visible) == [true, true, true])
    workspace.deleteTrainFilter("优先")
    #expect(workspace.document.savedFilters.isEmpty)
}

@Test func savedFilterKeepsQtPassengerPredicateQuirk() {
    let freight = Train(number: "H1", category: "货运", passenger: 0, origin: "", destination: "", color: .blue, stops: [])
    let document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [freight])
    var filter = SavedTrainFilter(name: "旅客")
    filter.passengerType = 2
    #expect(filter.matches(freight, in: document))
}

@Test func savedFilterEditorRetainsTypingLineButOmitsBlankRegexOnSave() {
    var draft = SavedTrainFilter(name: "编辑中")
    draft.useInclude = true
    draft.includes = ["^G", ""]
    draft.useType = true
    draft.types = ["高速"]
    let train = Train(number: "K1", category: "快速", origin: "", destination: "", color: .blue, stops: [])
    let document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [train])
    #expect(draft.includes.joined(separator: "\n") == "^G\n")
    let saved = draft.cleanedEditorLists()
    #expect(saved.includes == ["^G"])
    #expect(!saved.matches(train, in: document))
}

@Test func interpolatesMissingStationsByMileage() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20), .init(name: "丙", kilometer: 100)])
    var train = Train(number: "G1", category: "", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "丙", arrival: 530, departure: 530)])
    #expect(TimetableInterpolation.interpolate(train: &train, on: railway) == 1)
    #expect(train.stops[1].station == "乙" && train.stops[1].arrival == 490)
}

@Test func removesConsecutiveDuplicateStops() {
    var train = Train(number: "G1", category: "", origin: "", destination: "", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 12), .init(station: "乙", arrival: 13, departure: 15)])
    TrainOperations.removeConsecutiveDuplicateStops(from: &train)
    #expect(train.stops.count == 2 && train.stops.last?.departure == 15)
}

@Test func correctsTimetableOrderAcrossMidnight() {
    var train = Train(number: "G1", category: "", origin: "", destination: "", color: .blue, stops: [.init(station: "甲", arrival: 1_430, departure: 1_435), .init(station: "乙", arrival: 10, departure: 5)])
    // Frozen corrector reorders records; valid midnight crossing is not an
    // instruction to rewrite arrival/departure or declare endpoints.
    let original = train.stops
    #expect(TrainOperations.correctTimetable(&train) == 0)
    #expect(train.stops == original)
    #expect(train.origin.isEmpty && train.destination.isEmpty)
}

@Test func copiesArrivalAndDepartureWithinStop() {
    var stop = TimetableStop(station: "甲", arrival: 480, departure: 485, arrivalSecond: 12, departureSecond: 47, business: true, track: "2", note: "作业")
    TrainOperations.copyArrivalToDeparture(&stop)
    #expect(stop.arrival == 480 && stop.departure == 480 && stop.business && stop.track == "2")
    #expect(stop.arrivalSecond == 12 && stop.departureSecond == 12)
    stop.departure = 495
    TrainOperations.copyDepartureToArrival(&stop)
    #expect(stop.arrival == 495 && stop.departure == 495 && stop.note == "作业")
}

@Test func automaticallySetsPenStylesFromCategory() {
    var trains = [Train(number: "G1", category: "高速", origin: "", destination: "", color: .blue, stops: []), Train(number: "H1", category: "货运", origin: "", destination: "", color: .blue, stops: [])]
    TrainOperations.autoPenStyles(trains: &trains)
    #expect(trains[0].lineStyle == 1 && trains[0].lineWidth == 2 && trains[0].colorHex == Color.red.hexString)
    #expect(trains[1].lineStyle == 2 && trains[1].colorHex == Color.orange.hexString)
}

@Test func exchangesLegacyTRC() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 20)], forbids: [.init(name: "综合维修", from: "甲", to: "乙", start: 60, end: 120)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, colorHex: "#123456", stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 500, departure: 500)])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    let restored = try TRCExchange.decode(TRCExchange.encode(document, railway: railway), fallbackName: "测试")
    #expect(restored.railway.name == "测试线" && restored.trains.first?.number == "G1")
    #expect(restored.railway.forbids.first?.start == 60)
}

@Test func preservesSecondsNamesAndStationFlagsInTRC() throws {
    let railway = Railway(name: "测试线", stations: [
        .init(name: "甲", kilometer: 0, level: 2, visible: true, prevSingle: false),
        .init(name: "乙", kilometer: 20.6, level: 3, visible: false, prevSingle: true)
    ])
    let train = Train(number: "G1/G2", downNumber: "G1", upNumber: "G2", category: "高速",
                      origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 481,
                                    arrivalSecond: 7, departureSecond: 59, business: true, track: "2")])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [train])
    let encoded = try TRCExchange.encode(document, railway: railway)
    let text = try #require(String(data: encoded, encoding: .utf8))
    #expect(text.contains("乙,21,3,true,,false,4,1440,1440,"))
    #expect(text.contains("trf2,G1/G2,G1,G2,"))
    #expect(text.contains("甲,08:00:07,08:01:59,true,NA,2"))
    let restored = try TRCExchange.decode(encoded, fallbackName: "测试")
    #expect(restored.trains[0].downNumber == "G1")
    #expect(restored.trains[0].upNumber == "G2")
    #expect(restored.trains[0].stops[0].arrivalSecond == 7)
    #expect(restored.trains[0].stops[0].departureSecond == 59)
    #expect(restored.railway.stations[1].level == 3)
    #expect(restored.railway.stations[1].visible == false)
    #expect(restored.railway.stations[1].prevSingle == true)
}

@Test func exchangesTRCRoutingOrderWithQtIndices() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0)])
    let first = Train(number: "G1", category: "高速", origin: "甲", destination: "甲", color: .blue, stops: [])
    let second = Train(number: "G2", category: "高速", origin: "甲", destination: "甲", color: .blue, stops: [])
    let routing = TrainRouting(name: "交_路", model: "", owner: "", note: "", entries: [
        .init(trainNumber: "G2", link: true, virtual: false),
        .init(trainNumber: "虚拟", link: true, virtual: true),
        .init(trainNumber: "G1", link: false, virtual: false)
    ])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [first, second], routings: [routing])
    let encoded = try TRCExchange.encode(document, railway: railway)
    let text = try #require(String(data: encoded, encoding: .utf8))
    #expect(text.contains("trf2,G1,,,交-路_2"))
    #expect(text.contains("trf2,G2,,,交-路_0"))
    let restored = try TRCExchange.decode(encoded, fallbackName: "测试")
    #expect(restored.routings.count == 1)
    #expect(restored.routings[0].name == "交-路")
    #expect(restored.routings[0].entries.map(\.trainNumber) == ["G2", "G1"])
}

@Test func decodesGB18030TRC() throws {
    let source = "***Circuit***\n中文线路\n20\n甲,0,0,0,0,0,0,0,0,\n乙,20,0,0,0,0,0,0,0,\n===Train===\ntrf2,G1,G1,,\n甲\n乙\n甲,08:00,08:00,true,NA,\n乙,08:20,08:20,true,NA,\n"
    let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    let data = try #require(source.data(using: encoding))
    let document = try TRCExchange.decode(data, fallbackName: "测试")
    #expect(document.railway.name == "中文线路")
    #expect(document.railway.stations.map(\.name) == ["甲", "乙"])
}

@Test func importsETRCTrfTrain() throws {
    let text = "trf2,G1,G1,\n甲\n乙\n甲,08:00,08:00,true,NA,1\n乙,08:20,08:20,true,NA,2\n"
    let train = try TRFExchange.decode(Data(text.utf8), fallbackName: "fallback")
    #expect(train.number == "G1" && train.origin == "甲" && train.stops.count == 2)
}

@Test func importsSecondPrecisionAndDirectionalNamesFromTRF() throws {
    let text = "trf2,G1/G2,G1,G2,\n甲\n乙\n甲,08:00:07,08:01:59,true,NA,1\n"
    let train = try TRFExchange.decode(Data(text.utf8), fallbackName: "fallback")
    #expect(train.number == "G1/G2" && train.downNumber == "G1" && train.upNumber == "G2")
    #expect(train.stops[0].arrivalSecond == 7 && train.stops[0].departureSecond == 59)
}

@Test func preservesTrainStopOperationalFields() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["G1"],"timetable":[{"zhanming":"甲","ddsj":"08:00:31","cfsj":"08:02:47","business":true,"track":"3","note":"待避"}]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let stop = try #require(document.trains.first?.stops.first)
    #expect(stop.business)
    #expect(stop.track == "3")
    #expect(stop.note == "待避")
    #expect(stop.arrivalSecond == 31 && stop.departureSecond == 47)
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let row = ((root["trains"] as! [[String: Any]])[0]["timetable"] as! [[String: Any]])[0]
    #expect(row["business"] as? Bool == true)
    #expect(row["track"] as? String == "3")
    #expect(row["note"] as? String == "待避")
    #expect(row["ddsj"] as? String == "08:00:31" && row["cfsj"] as? String == "08:02:47")
}

@Test func projectsSecondsIntoDiagramGeometry() {
    #expect(DiagramRenderer.verticalDistance(kilometers: -12.5, pixelsPerKilometer: 4) == 50)
    #expect(DiagramRenderer.verticalDistance(kilometers: 12.5, pixelsPerKilometer: 0) == 0)
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(abs(renderer.timePosition(minute: 480, second: 30) - renderer.timePosition(minute: 480) - 1.2) < 0.0001)
    #expect(renderer.timePosition(minute: 480, second: 60) == renderer.timePosition(minute: 480, second: 59))
    #expect(renderer.minuteMark(minute: 489, second: 30) == "0")
    let floored = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, secondRoundOption: 1)
    #expect(floored.minuteMark(minute: 489, second: 30) == "9")
}

@Test @MainActor func zeroMileageScaleDoesNotInventStationSpacing() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let renderer = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil, scale: 1,
                                   startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25,
                                   pixelsPerKilometer: 0, periodHours: 24)
    #expect(renderer.gridYRanges == [52...52])
}

@Test @MainActor func zeroGridWidthsRemainCosmeticPenWidths() {
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1,
                                   startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25,
                                   periodHours: 24, defaultGridWidth: 0, boldGridWidth: 0)
    #expect(renderer.defaultGridWidth == 0 && renderer.boldGridWidth == 0)
}

@Test func preservesTrainPenStyle() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["G1"],"UI":{"Color":"#123456","LineWidth":2.5,"LineStyle":4},"timetable":[]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.trains[0].lineWidth == 2.5 && document.trains[0].lineStyle == 4)
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let ui = ((root["trains"] as! [[String: Any]])[0]["UI"] as! [String: Any])
    #expect(ui["LineWidth"] as? Double == 2.5 && ui["LineStyle"] as? Int == 4)
}

@Test func preservesStopOperationalFieldsDuringShiftAndCSVExchange() throws {
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 482, arrivalSecond: 13, departureSecond: 41, business: true, track: "1", note: "作业"), .init(station: "乙", arrival: 500, departure: 500)])
    var trains = [train]
    TrainOperations.shift(trains: &trains, identifiers: [], by: 5)
    #expect(trains[0].stops[0].business && trains[0].stops[0].track == "1" && trains[0].stops[0].note == "作业")
    #expect(trains[0].stops[0].arrivalSecond == 13 && trains[0].stops[0].departureSecond == 41)
    var document = DiagramDocument(title: "测试", railways: [], pages: [], trains: trains)
    _ = try CSVExchange.importTimetable(CSVExchange.timetableCSV(for: trains), into: &document)
    let restored = try #require(document.trains.first?.stops.first)
    #expect(restored.business && restored.track == "1" && restored.note == "作业")
}

@Test func automaticallySetsBusinessStopsFromPassengerStations() {
    let rail = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0, passenger: true), .init(name: "乙", kilometer: 10, passenger: false), .init(name: "丙", kilometer: 20, passenger: true)])
    var trains = [Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 490, departure: 492), .init(station: "丙", arrival: 505, departure: 505)])]
    #expect(TrainOperations.autoBusiness(trains: &trains, on: rail) == 2)
    #expect(trains[0].stops.map(\.business) == [true, false, true])
}

@Test func greedilyFindsConflictFreeDeparture() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let ruler = Ruler(name: "标准", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    let fixed = Train(number: "A", category: "客", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 490, departure: 490)])
    let target = Train(number: "B", category: "客", origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 480, departure: 480)])
    var document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [fixed, target])
    let result = GreedyPlanner.plan(trainID: target.id, ruler: ruler, in: &document, earliestDeparture: 480)
    #expect(result != nil)
    #expect(document.trains[1].stops[0].departure >= 483)
}

@Test @MainActor func rendersDiagramForExport() throws {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    #expect((DiagramExport.png(railway: railway, trains: [train])?.count ?? 0) > 100)
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, defaultGridWidth: 0.2, boldGridWidth: 5)
    let thinLine = try #require(renderer.verticalGridLines().first(where: { $0.level == .thin }))
    let boldLine = try #require(renderer.verticalGridLines().first(where: { $0.level == .bold }))
    #expect(renderer.gridLineWidth(for: thinLine) == 0.2)
    #expect(renderer.gridLineWidth(for: boldLine) == 5)
    #expect((DiagramExport.pdf(railways: [railway], trains: [train], gridColorHex: "#112233", textColorHex: "#445566", backgroundColorHex: "#DDEEFF", inverseColors: true)?.count ?? 0) > 100)
}

@Test @MainActor func rendersMultiRailwayPageWithPathAssignment() throws {
    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "接轨", kilometer: 10)])
    let second = Railway(name: "乙线", stations: [.init(name: "接轨", kilometer: 0), .init(name: "丙", kilometer: 20)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "接轨", arrival: 500, departure: 502), .init(station: "丙", arrival: 530, departure: 530)])
    let path = TrainPath(name: "跨线", note: "", startStation: "甲", segments: [.init(railwayName: "甲线", endStation: "接轨", direction: 0, mileage: 10), .init(railwayName: "乙线", endStation: "丙", direction: 0, mileage: 20)], trainNumbers: ["G1"], valid: true)
    #expect((DiagramExport.png(railways: [first, second], trains: [train], paths: [path], startHour: 8, endHour: 10)?.count ?? 0) > 100)
    let pdf = try #require(DiagramExport.pdf(railways: [first, second], trains: [train], paths: [path], startHour: 8, endHour: 10))
    #expect(pdf.count > 100)
    #expect(PDFDocument(data: pdf)?.pageCount == 1)
}

@Test @MainActor func resolvesPathGeometryAndHitTestingAcrossSharedStation() {
    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "接轨", kilometer: 10)])
    let second = Railway(name: "乙线", stations: [.init(name: "接轨", kilometer: 0), .init(name: "丙", kilometer: 20)])
    // Fix the pen width explicitly: this test measures the width=1 hit boundary,
    // independently of the inherited 高速 pen (native S6 scene case 55).
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue, lineWidth: 1, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "接轨", arrival: 500, departure: 502), .init(station: "丙", arrival: 530, departure: 530)])
    let path = TrainPath(name: "跨线", note: "", startStation: "甲", segments: [.init(railwayName: "甲线", endStation: "接轨", direction: 0, mileage: 10), .init(railwayName: "乙线", endStation: "丙", direction: 0, mileage: 20)], trainNumbers: ["G1"], valid: true)
    let renderer = DiagramRenderer(railways: [first, second], trains: [train], paths: [path], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    let stops = renderer.resolvedStops(for: train)
    #expect(stops.map(\.index) == [0, 1, 2])
    #expect(stops.map(\.y) == [52, 92, 322])
    let lines = renderer.resolvedLineSegments(for: train)
    #expect(lines.count == 2)
    #expect(lines.map { $0.map(\.index) } == [[0, 1], [1, 2]])
    #expect(renderer.nearestStop(to: CGPoint(x: renderer.timePosition(minute: 500), y: lines[1][0].y))?.index == 1)
    #expect(renderer.nearestStop(to: CGPoint(x: 130, y: 52))?.id == train.id)
    #expect(renderer.nearestStop(to: CGPoint(x: 130, y: 52))?.index == 0)
    #expect(renderer.nearestTrain(to: CGPoint(x: 153, y: 71)) == train.id)
    let narrowHit = DiagramRenderer(railways: [first, second], trains: [train], paths: [path], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, validWidth: 1)
    let wideHit = DiagramRenderer(railways: [first, second], trains: [train], paths: [path], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, validWidth: 12)
    #expect(narrowHit.nearestTrain(to: CGPoint(x: 153, y: 79)) == nil)
    // Qt's expanded pen is width * valid_width, hence its half width is
    // the distance tolerance. 79 lies just outside width=12; 78 lies inside.
    #expect(wideHit.nearestTrain(to: CGPoint(x: 153, y: 78)) == train.id)
    #expect(wideHit.nearestTrain(to: CGPoint(x: 153, y: 79)) == nil)
}

@Test func intervalPairQueryUsesExplicitMultiRailwayPath() throws {
    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0),
                                             .init(name: "接轨", kilometer: 10),
                                             .init(name: "丙", kilometer: 20)])
    let second = Railway(name: "乙线", stations: [.init(name: "接轨", kilometer: 0),
                                              .init(name: "丙", kilometer: 20)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "接轨", arrival: 500, departure: 502),
                              .init(station: "丙", arrival: 530, departure: 530)])
    let path = TrainPath(name: "跨线", note: "", startStation: "甲", segments: [
        .init(railwayName: "甲线", endStation: "接轨", direction: 0),
        .init(railwayName: "乙线", endStation: "丙", direction: 0)
    ], trainNumbers: ["G1"], valid: true)
    let firstRows = DiagramAnalysis.intervalPairCounts(on: first, trains: [train], centerStation: "甲",
                                                       asSource: true, paths: [path], allRailways: [first, second],
                                                       maxPassedStations: -1)
    #expect(firstRows.map(\.total) == [0, 1, 0])
    let secondRows = DiagramAnalysis.intervalPairCounts(on: second, trains: [train], centerStation: "接轨",
                                                        asSource: true, paths: [path], allRailways: [first, second],
                                                        maxPassedStations: -1)
    #expect(secondRows.map(\.total) == [0, 1])
    #expect(DiagramAnalysis.intervalCounts(on: first, trains: [train], paths: [path],
                                           allRailways: [first, second], maxPassedStations: -1).map(\.total) == [1, 0, 0, 0])
    #expect(DiagramAnalysis.intervalCounts(on: second, trains: [train], paths: [path],
                                           allRailways: [first, second], maxPassedStations: -1).map(\.total) == [1, 0])
    #expect(TrainRailwayBinding.pathRuns(for: train, path: path, railways: [first, second])
            .map { ($0.railwayName, $0.stops.map(\.index)) }.count == 2)
}

@Test func explicitPathBindingRestoresCursorAfterSingleStationSegment() throws {
    let railway = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0),
                                             .init(name: "乙", kilometer: 10),
                                             .init(name: "丙", kilometer: 20)])
    let train = Train(number: "G1", category: "高速", origin: "乙", destination: "丙", color: .blue,
                      stops: [.init(station: "乙", arrival: 480, departure: 480),
                              .init(station: "丙", arrival: 500, departure: 500)])
    let path = TrainPath(name: "两段", note: "", startStation: "甲", segments: [
        .init(railwayName: "甲线", endStation: "乙", direction: 0),
        .init(railwayName: "甲线", endStation: "丙", direction: 0)
    ], trainNumbers: ["G1"], valid: true)
    let runs = TrainRailwayBinding.pathRuns(for: train, path: path, railways: [railway])
    #expect(runs.count == 1)
    #expect(runs[0].stops.map(\.index) == [0, 1])

    let reverse = Train(number: "G2", category: "高速", origin: "丙", destination: "甲", color: .red,
                        stops: [.init(station: "丙", arrival: 510, departure: 510),
                                .init(station: "乙", arrival: 520, departure: 520),
                                .init(station: "甲", arrival: 530, departure: 530)])
    let reversePath = TrainPath(name: "上行", note: "", startStation: "丙",
                                segments: [.init(railwayName: "甲线", endStation: "甲", direction: 1)],
                                trainNumbers: ["G2"], valid: true)
    #expect(TrainRailwayBinding.pathRuns(for: reverse, path: reversePath, railways: [railway])
            .first?.stops.map(\.index) == [0, 1, 2])
}

@Test func usesPageSecondsPerPixelForGeometryAndRoundTrip() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"pages":[{"name":"图","railways":["测试"],"config":{"start_hour":8,"end_hour":10,"seconds_per_pix":30,"pixels_per_km":7.5,"seconds_per_pix_y":9}}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages[0].secondsPerPixel == 30)
    #expect(document.pages[0].pixelsPerKilometer == 7.5)
    #expect(document.pages[0].secondsPerPixelY == 9)
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: document.pages[0].secondsPerPixel, periodHours: 24)
    #expect(renderer.chartWidth == 430)
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let config = ((root["pages"] as! [[String: Any]])[0]["config"] as! [String: Any])
    #expect(config["seconds_per_pix"] as? Double == 30)
    #expect(config["pixels_per_km"] as? Double == 7.5)
    #expect(config["seconds_per_pix_y"] as? Double == 9)
}

@Test func roundTripsQtOrdinateRulerSelection() throws {
    let json = #"{"line":{"name":"测试","stations":[],"rulers":[{"name":"排图标尺","nodes":[]}],"ordinate":"排图标尺"}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.railways[0].ordinateRulerName == "排图标尺")
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    #expect((root["line"] as? [String: Any])?["ordinate"] as? String == "排图标尺")
}

@Test func usesOrdinateRulerForVerticalGeometry() {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 1)],
                          rulers: [.init(name: "排图标尺", intervals: [.init(from: "甲", to: "乙", runtime: 240, startAllowance: 0, stopAllowance: 0)])],
                          ordinateRulerName: "排图标尺")
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 500, departure: 500)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.resolvedStops(for: train).map(\.y) == [52, 72])
}

@Test func usesQtMileageCoefficientWithoutArtificialStationSpacing() {
    // Railway::calStationYCoeffByMile / yValueFromCoeff in Qt:
    // (station mile - explicit start_milestone) * pixels_per_km.
    // Frozen Railway::fromJson defaults start_milestone to 0, not first mile.
    let railway = Railway(name: "短区间", stations: [.init(name: "甲", kilometer: 10), .init(name: "乙", kilometer: 11)])
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 482, departure: 482)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, pixelsPerKilometer: 4, topMargin: 90, periodHours: 24)
    #expect(renderer.resolvedStops(for: train).map(\.y) == [130, 134])
    var explicit = railway
    explicit.preservedPayload["start_milestone"] = 10
    let shifted = DiagramRenderer(railways: [explicit], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, pixelsPerKilometer: 4, topMargin: 90, periodHours: 24)
    #expect(shifted.resolvedStops(for: train).map(\.y) == [90, 94])
}

@Test func hiddenIntermediateStationKeepsOrdinateRulerDistance() {
    let railway = Railway(name: "标尺线", stations: [
        .init(name: "甲", kilometer: 0),
        .init(name: "乙", kilometer: 1, visible: false),
        .init(name: "丙", kilometer: 2)
    ], rulers: [.init(name: "标尺", intervals: [
        .init(from: "甲", to: "乙", runtime: 120, startAllowance: 0, stopAllowance: 0),
        .init(from: "乙", to: "丙", runtime: 240, startAllowance: 0, stopAllowance: 0)
    ])], ordinateRulerName: "标尺")
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "丙", arrival: 500, departure: 500)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, secondsPerPixelY: 12, topMargin: 90, periodHours: 24)
    #expect(renderer.displayedStationNames() == ["甲", "丙"])
    #expect(renderer.resolvedStops(for: train).map(\.y) == [90, 120])
}

@Test func matchesQtHourlyGridRestartAndDashPolicy() throws {
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24,
                                   minutesPerVerticalLine: 7, minutesPerVerticalSecond: 14,
                                   minutesPerVerticalBold: 28)
    let lines = renderer.verticalGridLines()
    #expect(lines.map(\.minute) == [480, 487, 494, 501, 508, 515, 522, 529,
                                    540, 547, 554, 561, 568, 575, 582, 589, 600])
    #expect(lines[1].level == .thin)
    #expect(lines[2].level == .secondary)
    #expect(lines[4].level == .bold)
    #expect(renderer.isDashedVerticalGridLine(lines[1]))
    #expect(!renderer.isDashedVerticalGridLine(lines[2]))
    let dashedSecondary = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil,
                                          scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                          secondsPerPixel: 25, periodHours: 24,
                                          minutesPerVerticalLine: 7, minutesPerVerticalSecond: 14,
                                          minutesPerVerticalBold: 28, dashSecondLevelVerticalLines: true)
    #expect(!dashedSecondary.isDashedVerticalGridLine(lines[1]))
    #expect(dashedSecondary.isDashedVerticalGridLine(lines[2]))
}

@Test @MainActor func roundTripsQtPageMarginsAndUsesThemInGeometry() throws {
    let json = #"{"line":{"name":"甲线","stations":[]},"pages":[{"name":"图","railways":["甲线"],"config":{"margins":{"up":110,"down":75,"gap_between_railways":35,"left":235,"custom_margin":9}}}]}"#
    let decoded = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let page = try #require(decoded.pages.first)
    #expect(page.margins.up == 110)
    #expect(page.margins.down == 75)
    #expect(page.margins.gapBetweenRailways == 35)
    #expect(page.margins.left == 235)
    #expect(page.margins.right == 170) // Qt default for omitted fields
    #expect(page.margins.totalLeft(showRulerBar: false, showMileBar: false) == 130)
    #expect(page.margins.totalRight(showCountBar: false) == 110)

    let encoded = try QETRCFileEncoder.encode(decoded, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let marginJSON = (((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])?["margins"] as? [String: Any])
    #expect(marginJSON?["up"] as? Int == 110)
    #expect(marginJSON?["gap_between_railways"] as? Int == 35)
    #expect(marginJSON?["custom_margin"] as? Int == 9)

    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "甲末", kilometer: 10)])
    let second = Railway(name: "乙线", stations: [.init(name: "乙", kilometer: 0), .init(name: "乙末", kilometer: 20)])
    let trainA = Train(number: "A", category: "测试", origin: "甲", destination: "甲", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480)])
    let trainB = Train(number: "B", category: "测试", origin: "乙", destination: "乙", color: .blue, stops: [.init(station: "乙", arrival: 480, departure: 480)])
    let renderer = DiagramRenderer(railways: [first, second], trains: [trainA, trainB], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, topMargin: CGFloat(page.margins.up), bottomMargin: CGFloat(page.margins.down), gapBetweenRailways: CGFloat(page.margins.gapBetweenRailways), periodHours: 24)
    #expect(renderer.resolvedStops(for: trainA).first?.y == 110)
    #expect(renderer.resolvedStops(for: trainB).first?.y == 185)
    #expect(renderer.gridYRanges == [110...150, 185...265])
    #expect(renderer.chartHeight == 340)

    let workspace = DiagramWorkspace(document: decoded)
    var changed = page.margins
    changed.up = 120
    workspace.updateActivePageMargins(changed)
    #expect(workspace.activePage.margins.up == 120)
    workspace.duplicateActivePage()
    #expect(workspace.activePage.margins.up == 120)
}

@Test @MainActor func exportWidthIncludesQtMarginsAndFullTimeRange() throws {
    let railway = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0)])
    let margins = DiagramMargins()
    let renderer = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 18, maxPassedStations: 3,
                                   secondsPerPixel: 25, topMargin: CGFloat(margins.up),
                                   leftMargin: CGFloat(margins.totalLeft(showRulerBar: true, showMileBar: true)),
                                   rightMargin: CGFloat(margins.totalRight(showCountBar: true)), periodHours: 24)
    #expect(renderer.chartWidth == 1_830)
    let png = try #require(DiagramExport.png(railways: [railway], trains: [], startHour: 8, endHour: 18, margins: margins))
    let bitmap = try #require(NSBitmapImageRep(data: png))
    #expect(bitmap.pixelsWide == Int(renderer.chartWidth) * 2)
}

@Test @MainActor func copiesPageMarginsWithUndo() {
    var source = DiagramPage(name: "甲图", railwayNames: [])
    source.margins.up = 125
    source.margins.gapBetweenRailways = 45
    let target = DiagramPage(name: "乙图", railwayNames: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [source, target], trains: []))
    #expect(workspace.applyActivePageDisplaySettingsToAllPages() == 1)
    #expect(workspace.document.pages[1].margins == source.margins)
    workspace.undo()
    #expect(workspace.document.pages[1].margins == target.margins)
}

@Test func matchesOriginalQtConfigGeometryFixtures() throws {
    // These outputs were produced by Tests/QtReference/config_probe.cpp,
    // linked against the unmodified upstream config.cpp. Setting
    // QETRC_QT_CONFIG_PROBE also runs the Qt binary during this test.
    let cases: [(json: String, diagramWidth: Double, left: Int, right: Int)] = [
        (#"{}"#, 3_456, 220, 170),
        (#"{"start_hour":8,"end_hour":18,"seconds_per_pix":25,"show_ruler_bar":false,"show_mile_bar":false,"show_count_bar":false,"margins":{"up":110,"down":75,"gap_between_railways":35,"left":235,"right":190}}"#, 1_440, 130, 130),
        (#"{"show_ruler_bar":false,"show_mile_bar":false,"show_count_bar":false,"margins":{"left":0,"right":0}}"#, 3_456, -105, -60),
        (#"{"start_hour":20,"end_hour":4,"seconds_per_pix":25,"period_hours":24}"#, 1_152, 220, 170)
    ]
    for item in cases {
        let input = try JSONSerialization.jsonObject(with: Data(item.json.utf8)) as! [String: Any]
        let margins = DiagramMargins(json: input["margins"] as? [String: Any] ?? [:])
        let showRuler = input["show_ruler_bar"] as? Bool ?? true
        let showMile = input["show_mile_bar"] as? Bool ?? true
        let showCount = input["show_count_bar"] as? Bool ?? true
        let left = margins.totalLeft(showRulerBar: showRuler, showMileBar: showMile)
        let right = margins.totalRight(showCountBar: showCount)
        #expect(left == item.left)
        #expect(right == item.right)
        let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil,
                                       scale: 1, startHour: input["start_hour"] as? Int ?? 0,
                                       endHour: input["end_hour"] as? Int ?? 24,
                                       maxPassedStations: 3,
                                       secondsPerPixel: input["seconds_per_pix"] as? Double ?? 25,
                                       leftMargin: CGFloat(left), rightMargin: CGFloat(right),
                                       periodHours: input["period_hours"] as? Int ?? 24)
        #expect(abs(Double(renderer.chartWidth) - item.diagramWidth - Double(left + right)) < 0.001)

        if let probePath = ProcessInfo.processInfo.environment["QETRC_QT_CONFIG_PROBE"] {
            let process = Process()
            let standardInput = Pipe(), standardOutput = Pipe()
            process.executableURL = URL(fileURLWithPath: probePath)
            process.standardInput = standardInput
            process.standardOutput = standardOutput
            try process.run()
            standardInput.fileHandleForWriting.write(Data(item.json.utf8))
            standardInput.fileHandleForWriting.closeFile()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            let output = try JSONSerialization.jsonObject(with: standardOutput.fileHandleForReading.readDataToEndOfFile()) as! [String: Any]
            #expect(output["diagram_width"] as? Double == item.diagramWidth)
            #expect(output["left_margin"] as? Int == left)
            #expect(output["right_margin"] as? Int == right)
            let qtMargins = try #require(output["margins"] as? [String: Int])
            #expect(qtMargins == margins.json)
        }
    }
}

@Test func preservesAndRendersQtThreeLevelVerticalGrid() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"pages":[{"name":"图","railways":["测试"],"config":{"start_hour":8,"end_hour":9,"minutes_per_vertical_line":5,"minutes_per_vertical_second":15,"minutes_per_vertical_bold":30,"minute_mark_gap_pix":320}}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let page = document.pages[0]
    #expect(page.minutesPerVerticalLine == 5)
    #expect(page.minutesPerVerticalSecond == 15)
    #expect(page.minutesPerVerticalBold == 30)
    #expect(page.minuteMarkGapPixels == 320)

    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, minuteMarkGapPixels: 40, periodHours: 24, minutesPerVerticalLine: page.minutesPerVerticalLine, minutesPerVerticalSecond: page.minutesPerVerticalSecond, minutesPerVerticalBold: page.minutesPerVerticalBold)
    let lines = renderer.verticalGridLines()
    #expect(lines.count == 13)
    #expect(lines[0].level == .bold)
    #expect(lines[1].level == .thin)
    #expect(lines[3].level == .secondary)
    #expect(lines[6].level == .bold)
    // DiagramWidget::addTimeAxisMark formats an integer hour, not HH:mm.
    #expect(lines[12].hourLabel == "9")
    #expect(lines[3].minuteLabel == "15")

    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = ((root["pages"] as! [[String: Any]])[0]["config"] as! [String: Any])
    #expect(config["minutes_per_vertical_line"] as? Double == 5)
    #expect(config["minutes_per_vertical_second"] as? Double == 15)
    #expect(config["minutes_per_vertical_bold"] as? Double == 30)
    #expect(config["minute_mark_gap_pix"] as? Double == 320)
}

@Test @MainActor func roundTripsQtStationDwellLineSettingThroughStore() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"pages":[{"name":"图","railways":["测试"],"config":{"show_line_in_station":false}}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(!document.pages[0].showLineInStation)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateActivePage(showLineInStation: true)
    #expect(workspace.activePage.showLineInStation)
    workspace.undo()
    #expect(!workspace.activePage.showLineInStation)
    let data = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let config = ((root["pages"] as! [[String: Any]])[0]["config"] as! [String: Any])
    #expect(config["show_line_in_station"] as? Bool == false)
}

@Test @MainActor func roundTripsQtTimeMarkSettingThroughStore() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"pages":[{"name":"图","railways":["测试"],"config":{"show_time_mark":2}}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages[0].showTimeMark == 2)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateActivePage(showTimeMark: 0)
    #expect(workspace.activePage.showTimeMark == 0)
    workspace.undo()
    #expect(workspace.activePage.showTimeMark == 2)
    let data = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let config = ((root["pages"] as! [[String: Any]])[0]["config"] as! [String: Any])
    #expect(config["show_time_mark"] as? Int == 2)
}

@Test func appliesQtTimeMarkDisplayModes() {
    let first = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [])
    let second = Train(number: "G2", category: "高速", origin: "甲", destination: "乙", color: .red, stops: [])
    let hidden = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: first.id, scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showTimeMark: 0)
    #expect(!hidden.showsTimeMarks(for: first))
    let selected = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: first.id, scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showTimeMark: 1)
    #expect(selected.showsTimeMarks(for: first) && !selected.showsTimeMarks(for: second))
    let all = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showTimeMark: 2)
    #expect(all.showsTimeMarks(for: first) && all.showsTimeMarks(for: second))
}

@Test func filtersStationDisplayByQtLevelAndVisibility() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0, level: 3), .init(name: "乙", kilometer: 1, level: 4), .init(name: "丙", kilometer: 2, level: 1, visible: false)])
    let renderer = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showStationLevel: 3)
    #expect(renderer.isStationDisplayed(.init(name: "甲", kilometer: 0, level: 3)))
    #expect(!renderer.isStationDisplayed(.init(name: "乙", kilometer: 1, level: 4)))
    #expect(!renderer.isStationDisplayed(.init(name: "丙", kilometer: 2, level: 1, visible: false)))
    #expect(renderer.displayedStationNames() == ["甲"])
}

@Test @MainActor func roundTripsQtBoldStationLineLevelAndUsesItsOwnThreshold() throws {
    let json = ##"{"line":{"name":"甲线","stations":[]},"pages":[{"name":"日图","railways":["甲线"],"config":{"bold_line_level":3}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages.first?.boldLineLevel == 3)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateActivePage(boldLineLevel: 4)
    #expect(workspace.activePage.boldLineLevel == 4)
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(config?["bold_line_level"] as? Int == 4)

    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, boldLineLevel: 2)
    #expect(renderer.isStationLineBold(.init(name: "甲", kilometer: 0, level: 2)))
    #expect(!renderer.isStationLineBold(.init(name: "乙", kilometer: 1, level: 3)))
}

@Test func interpolatesAcrossDiagramPeriodAndAnnotatesEstimatedPasses() {
    let railway = Railway(name: "测试线", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10),
        .init(name: "丙", kilometer: 20), .init(name: "丁", kilometer: 30)
    ])
    var train = Train(number: "K1", category: "客", origin: "甲", destination: "丁", color: .blue,
                      stops: [.init(station: "甲", arrival: 1_400, departure: 1_410),
                              .init(station: "丁", arrival: 30, departure: 30)])
    #expect(TimetableInterpolation.interpolate(train: &train, on: railway, periodHours: 24) == 2)
    #expect(train.stops.map(\.station) == ["甲", "乙", "丙", "丁"])
    #expect(train.stops[1].arrival == 1_430)
    #expect(train.stops[2].arrival == 10) // Official addSecs normalizes the clock.
    #expect(train.stops[1].note == "推定")
    #expect(train.stops[1].business == false)
    #expect(train.stops.last?.arrival == 30) // Original records are untouched.
}

@Test @MainActor func appliesOnlyActivePageDisplaySettingsAcrossPagesWithUndo() {
    var first = DiagramPage(name: "日图", railwayNames: ["线"], note: "保留说明", startHour: 6, endHour: 22)
    first.secondsPerPixel = 18; first.pixelsPerKilometer = 7; first.secondsPerPixelY = 9; first.minutesPerVerticalLine = 5; first.minutesPerVerticalSecond = 15; first.minutesPerVerticalBold = 30
    first.gridColorHex = "#123456"; first.textColorHex = "#654321"; first.backgroundColorHex = "#ABCDEF"; first.inverseColors = true
    first.showLineInStation = false; first.showFullTrainName = true; first.showTimeMark = 2; first.showStationLevel = 3; first.boldLineLevel = 1
    first.linkLineLabelType = 2; first.linkLineColor = 1; first.validWidth = 9; first.trainNameMarkStyle = 1
    let second = DiagramPage(name: "夜图", railwayNames: ["线"], note: "夜间", startHour: 18, endHour: 6)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [Railway(name: "线", stations: [])], pages: [first, second], trains: []))
    #expect(workspace.applyActivePageDisplaySettingsToAllPages() == 1)
    let copied = workspace.document.pages[1]
    #expect(copied.secondsPerPixel == 18 && copied.minutesPerVerticalBold == 30)
    #expect(copied.pixelsPerKilometer == 7 && copied.secondsPerPixelY == 9)
    #expect(!copied.showLineInStation && copied.showFullTrainName && copied.showTimeMark == 2)
    #expect(copied.showStationLevel == 3 && copied.boldLineLevel == 1)
    #expect(copied.gridColorHex == "#123456" && copied.textColorHex == "#654321" && copied.backgroundColorHex == "#ABCDEF" && copied.inverseColors)
    #expect(copied.linkLineLabelType == 2 && copied.linkLineColor == 1)
    #expect(copied.validWidth == 9 && copied.trainNameMarkStyle == 1)
    #expect(copied.name == "夜图" && copied.note == "夜间" && copied.startHour == 18 && copied.endHour == 6)
    workspace.undo()
    #expect(workspace.document.pages[1].secondsPerPixel == 25)
    #expect(workspace.document.pages[1].gridColorHex == "#AAAA7F" && !workspace.document.pages[1].inverseColors)
    #expect(workspace.document.pages[1].linkLineLabelType == 0 && workspace.document.pages[1].linkLineColor == 0)
    #expect(workspace.document.pages[1].validWidth == 3 && workspace.document.pages[1].trainNameMarkStyle == 0)
    #expect(workspace.document.pages[1].note == "夜间")
}

@Test @MainActor func exchangesTrainIntervalsWithQtBoundaryTimeSemanticsAndUndo() {
    let first = Train(number: "A1", category: "客", origin: "甲", destination: "丁", color: .blue, stops: [
        .init(station: "甲", arrival: 100, departure: 101), .init(station: "乙", arrival: 110, departure: 111),
        .init(station: "丙", arrival: 120, departure: 121), .init(station: "丁", arrival: 130, departure: 131)
    ])
    let second = Train(number: "B1", category: "客", origin: "戊", destination: "辛", color: .red, stops: [
        .init(station: "戊", arrival: 200, departure: 201), .init(station: "己", arrival: 210, departure: 211),
        .init(station: "庚", arrival: 220, departure: 221), .init(station: "辛", arrival: 230, departure: 231)
    ])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    #expect(workspace.exchangeTrainInterval(firstID: first.id, firstRange: 1...2, secondID: second.id, secondRange: 1...2, includeStart: false, includeEnd: false))
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "己", "庚", "丁"])
    #expect(workspace.document.trains[1].stops.map(\.station) == ["戊", "乙", "丙", "辛"])
    // Excluded endpoints retain their original arrival/departure, just as Qt
    // swaps them before splicing the selected station rows.
    #expect(workspace.document.trains[0].stops[1].arrival == 110)
    #expect(workspace.document.trains[0].stops[2].departure == 121)
    #expect(workspace.document.trains[0].origin == "甲" && workspace.document.trains[0].destination == "丁")
    workspace.undo()
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "乙", "丙", "丁"])
    #expect(workspace.document.trains[1].stops.map(\.station) == ["戊", "己", "庚", "辛"])
}

@Test @MainActor func adjustsTimetableRangeUsingQtBoundarySemanticsAndUndo() {
    let train = Train(number: "G1", category: "客", origin: "甲", destination: "丁", color: .blue, stops: [
        .init(station: "甲", arrival: 100, departure: 101), .init(station: "乙", arrival: 110, departure: 111),
        .init(station: "丙", arrival: 120, departure: 121), .init(station: "丁", arrival: 130, departure: 131)
    ])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.selectedTrainID = train.id
    #expect(workspace.adjustSelectedTrainTimetable(range: 1...2, by: 5, includeStartArrival: false, includeEndDeparture: false))
    let stops = workspace.document.trains[0].stops
    #expect(stops[1].arrival == 110 && stops[1].departure == 116)
    #expect(stops[2].arrival == 125 && stops[2].departure == 121)
    #expect(stops[0].arrival == 100 && stops[3].departure == 131)
    workspace.undo()
    #expect(workspace.document.trains[0].stops[1].departure == 111)
    #expect(workspace.document.trains[0].stops[2].arrival == 120)
}

@Test @MainActor func globallyInterpolatesOnlyRailwaysBoundByTrainPath() {
    let firstRail = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)])
    let secondRail = Railway(name: "乙线", stations: [.init(name: "丙", kilometer: 0), .init(name: "丁", kilometer: 10), .init(name: "戊", kilometer: 20)])
    let unrelated = Railway(name: "无关线", stations: [.init(name: "甲", kilometer: 0), .init(name: "错误站", kilometer: 10), .init(name: "戊", kilometer: 20)])
    let train = Train(number: "G1", category: "客", origin: "甲", destination: "戊", color: .blue, stops: [
        .init(station: "甲", arrival: 480, departure: 480), .init(station: "丙", arrival: 510, departure: 510), .init(station: "戊", arrival: 540, departure: 540)
    ])
    let path = TrainPath(name: "跨线径路", note: "", startStation: "甲", segments: [
        .init(railwayName: "甲线", endStation: "丙"), .init(railwayName: "乙线", endStation: "戊")
    ], trainNumbers: ["G1"], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [firstRail, secondRail, unrelated], pages: [], trains: [train], paths: [path]))
    workspace.selectedTrainID = train.id
    workspace.interpolateSelectedTrainGlobally()
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "乙", "丙", "丁", "戊"])
    #expect(workspace.document.trains[0].stops.map(\.station).contains("错误站") == false)
    #expect(workspace.document.trains[0].stops[1].note == "推定" && workspace.document.trains[0].stops[3].note == "推定")
}

@Test @MainActor func roundTripsQtDashedSecondaryVerticalGridSetting() throws {
    let json = ##"{"line":{"name":"甲线","stations":[]},"pages":[{"name":"日图","railways":["甲线"],"config":{"dash_as_second_level_vline":true}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages.first?.dashSecondLevelVerticalLines == true)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateActivePage(dashSecondLevelVerticalLines: false)
    workspace.updateActivePage(dashSecondLevelVerticalLines: true)
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(config?["dash_as_second_level_vline"] as? Bool == true)
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 1, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, minutesPerVerticalLine: 10, minutesPerVerticalSecond: 30, minutesPerVerticalBold: 60, dashSecondLevelVerticalLines: true)
    #expect(renderer.verticalGridLines().contains { $0.level == .secondary && renderer.isDashedVerticalGridLine($0) })
}

@Test func roundTripsQtPageDrawingColors() throws {
    let json = ##"{"line":{"name":"甲线","stations":[]},"pages":[{"name":"日图","railways":["甲线"],"config":{"grid_color":"#112233","text_color":"#445566","background_color":"#778899","inverse_color":true,"default_grid_width":1.25,"bold_grid_width":3.5,"valid_width":7,"train_name_mark_style":1,"floating_link_line":false,"base_link_height":8,"step_link_height":6,"second_round_option":1}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages.first?.gridColorHex == "#112233")
    #expect(document.pages.first?.textColorHex == "#445566")
    #expect(document.pages.first?.backgroundColorHex == "#778899")
    #expect(document.pages.first?.inverseColors == true)
    #expect(document.pages.first?.defaultGridWidth == 1.25)
    #expect(document.pages.first?.boldGridWidth == 3.5)
    #expect(document.pages.first?.validWidth == 7)
    #expect(document.pages.first?.trainNameMarkStyle == 1)
    #expect(document.pages.first?.floatingLinkLine == false && document.pages.first?.baseLinkHeight == 8 && document.pages.first?.stepLinkHeight == 6)
    #expect(document.pages.first?.secondRoundOption == 1)
    let data = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(config?["default_grid_width"] as? Double == 1.25)
    #expect(config?["bold_grid_width"] as? Double == 3.5)
    #expect(config?["valid_width"] as? Int == 7)
    #expect(config?["train_name_mark_style"] as? Int == 1)
    #expect(config?["floating_link_line"] as? Bool == false && config?["base_link_height"] as? Int == 8 && config?["step_link_height"] as? Int == 6)
    #expect(config?["second_round_option"] as? Int == 1)
    #expect(config?["grid_color"] as? String == "#112233")
    #expect(config?["inverse_color"] as? Bool == true)
    let renderer = DiagramRenderer(railways: [], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 1, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, defaultGridWidth: 1.25, boldGridWidth: 3.5, gridColorHex: "#112233", inverseColors: true)
    #expect(renderer.resolvedColorHex("#112233") == "#EEDDCC")
    #expect(renderer.defaultGridWidth == 1.25 && renderer.boldGridWidth == 3.5)
}

@Test @MainActor func honorsQtPageHiddenTrainTypesInRenderingAndExportConfig() throws {
    let json = ##"{"line":{"name":"甲线","stations":[{"name":"甲","mile":0},{"name":"乙","mile":10}]},"pages":[{"name":"日图","railways":["甲线"],"config":{"not_show_types":["货运"]}}],"trains":[{"checi":["K1"],"type":"客运","sfz":"甲","zdz":"乙","timetable":[{"zhanming":"甲","ddsj":"08:00:00","cfsj":"08:00:00"},{"zhanming":"乙","ddsj":"08:20:00","cfsj":"08:20:00"}]},{"checi":["H1"],"type":"货运","sfz":"甲","zdz":"乙","timetable":[{"zhanming":"甲","ddsj":"08:10:00","cfsj":"08:10:00"},{"zhanming":"乙","ddsj":"08:30:00","cfsj":"08:30:00"}]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages[0].hiddenCategories == ["货运"])
    let renderer = DiagramRenderer(railways: document.railways, trains: document.trains, paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, hiddenCategories: document.pages[0].hiddenCategories)
    #expect(renderer.isTrainDisplayed(document.trains[0]))
    #expect(!renderer.isTrainDisplayed(document.trains[1]))
    let workspace = DiagramWorkspace(document: document)
    workspace.setCategory("客运", hiddenOnActivePage: true)
    #expect(workspace.activePage.hiddenCategories == ["客运", "货运"])
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(Set(config?["not_show_types"] as? [String] ?? []) == ["客运", "货运"])
}

@Test @MainActor func rendersQtRoutingLinksWithSelectionAndDurationRules() throws {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let first = Train(number: "G1", category: "客运", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let second = Train(number: "G2", category: "客运", origin: "乙", destination: "甲", color: .red, stops: [.init(station: "乙", arrival: 530, departure: 530), .init(station: "甲", arrival: 560, departure: 560)])
    let routing = TrainRouting(name: "测试交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false), .init(trainNumber: "G2", link: true, virtual: false)])
    let renderer = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.routingLinks().count == 1)
    #expect(renderer.routingLinks()[0].station == "乙")
    #expect(renderer.routingLinks()[0].departure == 510 && renderer.routingLinks()[0].arrival == 530)
    #expect(renderer.routingLinkHeights() == [0: 5])
    let third = Train(number: "G3", category: "客运", origin: "甲", destination: "乙", color: .green, stops: [.init(station: "甲", arrival: 485, departure: 485), .init(station: "乙", arrival: 512, departure: 512)])
    let fourth = Train(number: "G4", category: "客运", origin: "乙", destination: "甲", color: .orange, stops: [.init(station: "乙", arrival: 535, departure: 535), .init(station: "甲", arrival: 565, departure: 565)])
    let overlappingRouting = TrainRouting(name: "重叠交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G3", link: true, virtual: false), .init(trainNumber: "G4", link: true, virtual: false)])
    let layeredRenderer = DiagramRenderer(railways: [railway], trains: [first, second, third, fourth], paths: [], routings: [routing, overlappingRouting], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(layeredRenderer.routingLinkHeights() == [0: 5, 1: 10])
    let configuredLayers = DiagramRenderer(railways: [railway], trains: [first, second, third, fourth], paths: [], routings: [routing, overlappingRouting], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, baseLinkHeight: 8, stepLinkHeight: 6)
    #expect(configuredLayers.routingLinkHeights() == [0: 8, 1: 14])
    let fixedLinks = DiagramRenderer(railways: [railway], trains: [first, second, third, fourth], paths: [], routings: [routing, overlappingRouting], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, floatingLinkLine: false)
    #expect(fixedLinks.routingLinkHeights() == [0: 0, 1: 0])

    let namedRenderer = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, linkLineLabelType: 2)
    #expect(namedRenderer.routingLinks().first?.label == "测试交路")
    let trainRenderer = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, linkLineLabelType: 1)
    #expect(trainRenderer.routingLinks().first?.label == "G2")
    let linkedNameMarks = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, trainNameMarkStyle: 1)
    // Frozen setEndItem suppresses Link-style ends for non-local post links,
    // not ordinary local handovers (actual S6 Qt scene case 34).
    #expect(linkedNameMarks.showsEndLabel(for: first))
    #expect(!linkedNameMarks.showsStartLabel(for: second))
    #expect(linkedNameMarks.showsStartLabel(for: first))
    #expect(linkedNameMarks.showsEndLabel(for: second))
    let textColored = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, linkLineColor: 1)
    #expect(textColored.linkLineColor == 1)
    let selectedOnly = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, showLinkLines: 1)
    #expect(selectedOnly.routingLinks().isEmpty)
    let tooShort = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], routings: [routing], selectedTrainID: first.id, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, maxLinkLineDuration: 10)
    #expect(tooShort.routingLinks().isEmpty)
    let json = ##"{"line":{"name":"测试","stations":[]},"pages":[{"name":"日图","railways":["测试"],"config":{"show_link_line":1,"show_non_local_link_lines":false,"max_link_line_duration":45,"link_line_label_type":2,"link_line_color":1}}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.pages[0].showLinkLines == 1 && !document.pages[0].showNonLocalLinkLines && document.pages[0].maxLinkLineDuration == 45 && document.pages[0].linkLineLabelType == 2 && document.pages[0].linkLineColor == 1)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateActivePage(showLinkLines: 2, maxLinkLineDuration: 60, linkLineLabelType: 1, linkLineColor: 0)
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = ((root["pages"] as? [[String: Any]])?.first?["config"] as? [String: Any])
    #expect(config?["show_link_line"] as? Int == 2 && config?["max_link_line_duration"] as? Int == 60 && config?["link_line_label_type"] as? Int == 1 && config?["link_line_color"] as? Int == 0)
}

@Test @MainActor func appliesOrderedQtTypeRegexRulesInsteadOfFixedPrefixes() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"type_regex":[["定制货运","^G9\\d+$",false],["定制客运","^G\\d+$",true]],"trains":[{"checi":["G9001"],"type":"未分类","passenger":1,"timetable":[]},{"checi":["G123"],"type":"未分类","passenger":0,"timetable":[]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.typeRules.map(\.category) == ["定制货运", "定制客运"])
    let workspace = DiagramWorkspace(document: document)
    workspace.inferAllTrainTypes()
    #expect(workspace.document.trains[0].category == "定制货运" && workspace.document.trains[0].passenger == 0)
    #expect(workspace.document.trains[1].category == "定制客运" && workspace.document.trains[1].passenger == 1)
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let rules = (root["config"] as? [String: Any])?["type_regex"] as? [[Any]]
    #expect(rules?.count == 2 && rules?.first?[0] as? String == "定制货运")
}

@Test @MainActor func editsQtTypeRulesThroughStoreWithUndo() {
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [], typeRules: [
        .init(category: "甲", pattern: "^A", passenger: true), .init(category: "乙", pattern: "^B", passenger: false)
    ]))
    workspace.updateTypeRule(at: 0, category: "新甲", pattern: "^C", passenger: false)
    #expect(workspace.document.typeRules[0].category == "新甲" && workspace.document.typeRules[0].pattern == "^C" && !workspace.document.typeRules[0].passenger)
    workspace.moveTypeRule(from: IndexSet(integer: 0), to: 2)
    #expect(workspace.document.typeRules.map(\.category) == ["乙", "新甲"])
    workspace.undo()
    #expect(workspace.document.typeRules.map(\.category) == ["新甲", "乙"])
    workspace.removeTypeRule(at: 0)
    #expect(workspace.document.typeRules.map(\.category) == ["乙"])
}

@Test @MainActor func appliesQtTypeDefaultColorsAndLineStyles() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"default_colors":{"高速":"#123456","default":"#ABCDEF"},"line_styles":{"高速":[2,2.5],"default":[3,1.2]},"trains":[{"checi":["G1"],"type":"高速","timetable":[]},{"checi":["X1"],"type":"其他","timetable":[]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.typeStyles["高速"] == TrainTypeStyle(colorHex: "#123456", lineStyle: 2, lineWidth: 2.5))
    #expect(document.trains[0].colorHex == "#123456" && document.trains[0].lineStyle == 2 && document.trains[0].lineWidth == 2.5)
    // Qt findOrCreate("其他") uses defaultPen, not defaultType ("其他_").
    #expect(document.trains[1].colorHex == "#008000" && document.trains[1].lineStyle == 1 && document.trains[1].lineWidth == 1)
    #expect(document.typeStyles["其他_"] == TrainTypeStyle(colorHex: "#ABCDEF", lineStyle: 3, lineWidth: 1.2))
    let workspace = DiagramWorkspace(document: document)
    workspace.autoSetPenStyles()
    #expect(workspace.document.trains[0].colorHex == "#123456" && workspace.document.trains[1].colorHex == "#008000")
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let config = root["config"] as! [String: Any]
    #expect((config["default_colors"] as? [String: String])?["高速"] == "#123456")
    #expect(((config["line_styles"] as? [String: [Any]])?["高速"]?.first as? Int) == 2)
    let savedTrains = root["trains"] as! [[String: Any]]
    #expect((savedTrains[0]["UI"] as? [String: Any])?.isEmpty == true)
    #expect((savedTrains[1]["UI"] as? [String: Any])?.isEmpty == true)
    var editedRoot = root
    var editedConfig = config
    var colors = editedConfig["default_colors"] as! [String: String]
    colors["高速"] = "#654321"
    editedConfig["default_colors"] = colors
    editedRoot["config"] = editedConfig
    let reopened = try QETRCFileDecoder.decode(JSONSerialization.data(withJSONObject: editedRoot), fallbackName: "测试")
    #expect(reopened.trains[0].colorHex == "#654321")
}

@Test func skippedMalformedTrainDoesNotShiftTypeStyleResolution() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"default_colors":{"高速":"#123456","普速":"#ABCDEF"},"line_styles":{"高速":[2,2.5],"普速":[3,1.2]},"trains":[{"checi":[],"type":"普速","timetable":[]},{"checi":["G1"],"type":"高速","UI":{"Color":"#FEDCBA"},"timetable":[]},{"checi":["K1"],"type":"普速","UI":{"LineWidth":0},"timetable":[]}] }"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.trains.count == 2)
    #expect(document.trains[0].number == "G1" && document.trains[0].colorHex == "#FEDCBA")
    #expect(document.trains[0].lineStyle == 1 && document.trains[0].lineWidth == 2.5)
    #expect(document.trains[1].number == "K1" && document.trains[1].colorHex == "#ABCDEF")
    #expect(document.trains[1].lineStyle == 1 && document.trains[1].lineWidth == 1.2)
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let savedTrains = root["trains"] as! [[String: Any]]
    #expect((savedTrains[0]["UI"] as? [String: Any])?["Color"] as? String == "#FEDCBA")
    // Keep the source's zero-width inheritance marker, not its resolved value.
    // Qt Train::fromJson treats width zero as the type width (train.cpp:89).
    #expect((savedTrains[1]["UI"] as? [String: Any])?["LineWidth"] as? Double == 0)
    let reopened = try QETRCFileDecoder.decode(encoded, fallbackName: "测试")
    #expect(reopened.trains[1].lineWidth == 1.2)
}

@Test func roundTripsExtendedQtTrainTimesWithoutWrappingAtMidnight() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["N1"],"timetable":[{"zhanming":"甲","ddsj":"25:10:12","cfsj":"26:05:34"}]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let stop = try #require(document.trains.first?.stops.first)
    #expect(stop.arrival == 1_510 && stop.arrivalSecond == 12)
    #expect(stop.departure == 1_565 && stop.departureSecond == 34)
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let row = ((root["trains"] as! [[String: Any]])[0]["timetable"] as! [[String: Any]])[0]
    #expect(row["ddsj"] as? String == "25:10:12")
    #expect(row["cfsj"] as? String == "26:05:34")
    #expect(try CSVExchange.timetableCSV(for: document.trains).contains("25:10:12,26:05:34"))

    if let probePath = ProcessInfo.processInfo.environment["QETRC_QT_CONFIG_PROBE"] {
        let process = Process()
        let standardInput = Pipe(), standardOutput = Pipe()
        process.executableURL = URL(fileURLWithPath: probePath)
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        try process.run()
        standardInput.fileHandleForWriting.write(Data(#"{"train_time":"25:10:12"}"#.utf8))
        standardInput.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let output = try JSONSerialization.jsonObject(with: standardOutput.fileHandleForReading.readDataToEndOfFile()) as! [String: Any]
        #expect(output["train_time_hms"] as? String == row["ddsj"] as? String)
    }
}

@Test func normalisesSameMinuteSecondWrapAgainstQtTrainTime() throws {
    let stops = [TimetableStop(station: "甲", arrival: 480, departure: 480, arrivalSecond: 50, departureSecond: 50),
                 TimetableStop(station: "乙", arrival: 480, departure: 480, arrivalSecond: 10, departureSecond: 10)]
    let normalised = DiagramAnalysis.normalised(stops, periodHours: 24)
    #expect(normalised[1].arrival == 1_920)
    let elapsed = (normalised[1].arrival - normalised[0].departure) * 60
        + normalised[1].arrivalSecond - normalised[0].departureSecond
    #expect(elapsed == 86_360)
    let sameStop = DiagramAnalysis.normalised([.init(station: "甲", arrival: 480, departure: 480,
                                                     arrivalSecond: 50, departureSecond: 10)])
    #expect(sameStop[0].departure == 1_920)

    if let probePath = ProcessInfo.processInfo.environment["QETRC_QT_CONFIG_PROBE"] {
        let process = Process()
        let standardInput = Pipe(), standardOutput = Pipe()
        process.executableURL = URL(fileURLWithPath: probePath)
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        try process.run()
        standardInput.fileHandleForWriting.write(Data(#"{"time_from":"08:00:50","time_to":"08:00:10"}"#.utf8))
        standardInput.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let output = try JSONSerialization.jsonObject(with: standardOutput.fileHandleForReading.readDataToEndOfFile()) as! [String: Any]
        #expect((output["seconds_to"] as? Int).map { $0 + 24 * 3_600 } == elapsed)
    }
}

@Test @MainActor func drawsAndHitsSameMinuteWrapUsingQtRelativeX() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "N1", category: "夜行", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480, arrivalSecond: 50, departureSecond: 50),
                              .init(station: "乙", arrival: 480, departure: 480, arrivalSecond: 10, departureSecond: 10)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 32, maxPassedStations: 3, secondsPerPixel: 25,
                                   periodHours: 24)
    let startX = renderer.lineTimePosition(minute: 480, second: 50, relativeTo: 480, startSecond: 50)
    let endX = renderer.lineTimePosition(minute: 480, second: 10, relativeTo: 480, startSecond: 50)
    // Frozen TrainItem projects each endpoint from page start. The path then
    // crosses the right/left boundary instead of moving the endpoint one day.
    #expect(abs(endX - startX + CGFloat(40.0 / 25)) < 0.001)
    let pieces = renderer.makeScene().strokes
    #expect(pieces.count == 2)
    if let first = pieces.first {
        #expect(renderer.nearestTrain(to: CGPoint(x: (first.from.x+first.to.x)/2,y: (first.from.y+first.to.y)/2)) == train.id)
    }
    #expect(renderer.nearestStop(to: CGPoint(x: endX, y: 92))?.index == 1)
}

@Test @MainActor func wrapsTrainTranslationAndRangeAdjustmentsAtConfiguredPeriod() throws {
    let original = Train(number: "N1", category: "夜行", origin: "甲", destination: "乙", color: .blue,
                         stops: [.init(station: "甲", arrival: 2_879, departure: 2_879,
                                       arrivalSecond: 40, departureSecond: 40),
                                 .init(station: "乙", arrival: 2, departure: 3,
                                       arrivalSecond: 5, departureSecond: 15)])
    var trains = [original]
    TrainOperations.shift(trains: &trains, identifiers: [], by: 5, periodHours: 48)
    #expect(trains[0].stops[0].arrival == 4 && trains[0].stops[0].arrivalSecond == 40)
    #expect(trains[0].stops[1].arrival == 7 && trains[0].stops[1].departureSecond == 15)
    #expect(TrainOperations.shiftedMinute(1, by: -5, periodHours: 24) == 1_436)

    let document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [original],
                                   options: DiagramOptions(periodHours: 48))
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedTrainID = original.id
    workspace.shiftTrain(original.id, by: 5)
    #expect(workspace.document.trains[0].stops[0].departure == 4)
    workspace.undo()
    #expect(workspace.document.trains[0].stops[0].departure == 2_879)
    workspace.selectedTrainID = original.id
    workspace.duplicateSelectedTrain(offset: 5)
    #expect(workspace.document.trains.last?.stops[0].arrival == 4)
    workspace.undo()
    workspace.shiftStop(original.id, 0, by: 5)
    #expect(workspace.document.trains[0].stops[0].arrival == 4)
    workspace.undo()
    workspace.selectedTrainID = original.id
    #expect(workspace.adjustSelectedTrainTimetable(range: 0...1, by: 5,
                                                    includeStartArrival: false,
                                                    includeEndDeparture: false))
    #expect(workspace.document.trains[0].stops[0].arrival == 2_879)
    #expect(workspace.document.trains[0].stops[0].departure == 4)
    #expect(workspace.document.trains[0].stops[1].departure == 3)

    if let probePath = ProcessInfo.processInfo.environment["QETRC_QT_CONFIG_PROBE"] {
        let process = Process()
        let standardInput = Pipe(), standardOutput = Pipe()
        process.executableURL = URL(fileURLWithPath: probePath)
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        try process.run()
        standardInput.fileHandleForWriting.write(Data(#"{"train_time":"47:59:40","shift_minutes":5,"period_hours":48}"#.utf8))
        standardInput.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let output = try JSONSerialization.jsonObject(with: standardOutput.fileHandleForReading.readDataToEndOfFile()) as! [String: Any]
        #expect(output["shifted_time_hms"] as? String == "0:04:40")
    }
}

@Test @MainActor func preservesAndEditsVirtualRoutingTerminals() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"circuits":[{"name":"交路","order":[{"checi":"虚拟1","virtual":true,"link":false,"start":"甲","end":"乙"},{"checi":"G1","virtual":false,"link":true,"start":"忽略","end":"忽略"}]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.routings[0].entries[0].startStation == "甲")
    #expect(document.routings[0].entries[0].endStation == "乙")
    let workspace = DiagramWorkspace(document: document)
    workspace.updateRoutingEntry(routingIndex: 0, entryIndex: 0, link: true, startStation: "丙", endStation: "丁")
    #expect(workspace.document.routings[0].entries[0].startStation == "丙")
    #expect(workspace.document.routings[0].entries[0].endStation == "丁")
    #expect(workspace.document.routings[0].entries[0].link)
    workspace.undo()
    #expect(workspace.document.routings[0].entries[0].startStation == "甲")
    let encoded = try QETRCFileEncoder.encode(workspace.document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let order = ((root["circuits"] as! [[String: Any]])[0]["order"] as! [[String: Any]])
    #expect(order[0]["start"] as? String == "甲" && order[0]["end"] as? String == "乙")
    #expect(order[1]["start"] as? String == "" && order[1]["end"] as? String == "")
    let restored = try QETRCFileDecoder.decode(encoded, fallbackName: "测试")
    #expect(restored.routings[0].entries[0].startStation == "甲")
    workspace.addVirtualRoutingEntry(to: 0)
    #expect(workspace.document.routings[0].entries.last?.virtual == true)
    workspace.removeRoutingEntry(routingIndex: 0, entryIndex: 2)
    #expect(workspace.document.routings[0].entries.count == 2)
}

@Test @MainActor func preservesQtNoPenStyleForTypeAndTrain() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"line_styles":{"隐藏":[0,2]},"default_colors":{"隐藏":"#123456"},"trains":[{"checi":["A1"],"type":"隐藏","timetable":[]},{"checi":["A2"],"type":"隐藏","UI":{"LineStyle":0,"LineWidth":2},"timetable":[]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.typeStyles["隐藏"]?.lineStyle == 0)
    #expect(document.trains.map(\.lineStyle) == [0, 0])
    let renderer = DiagramRenderer(railways: document.railways, trains: document.trains, paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 0, endHour: 24, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(!renderer.drawsTrainStroke(for: document.trains[0]))
    #expect(!renderer.drawsTrainStroke(for: document.trains[1]))
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    #expect((((root["config"] as! [String: Any])["line_styles"] as! [String: [Any]])["隐藏"]?[0] as? Int) == 0)
    let savedTrains = root["trains"] as! [[String: Any]]
    #expect((savedTrains[0]["UI"] as? [String: Any])?.isEmpty == true)
    #expect((savedTrains[1]["UI"] as? [String: Any])?["LineStyle"] as? Int == 0)
    let workspace = DiagramWorkspace(document: document)
    workspace.updateTrainPresentation(id: document.trains[0].id, lineStyle: 1)
    #expect(workspace.document.trains[0].lineStyle == 1)
    workspace.undo()
    #expect(workspace.document.trains[0].lineStyle == 0)
    workspace.updateTypeStyle(named: "隐藏", lineStyle: 1)
    #expect(workspace.document.typeStyles["隐藏"]?.lineStyle == 1)
    workspace.undo()
    #expect(workspace.document.typeStyles["隐藏"]?.lineStyle == 0)
}

@Test @MainActor func separateWindowStoresKeepDocumentsAndUndoIndependent() {
    let first = DiagramWorkspace(document: .preview)
    let second = DiagramWorkspace(document: .preview)
    let originalCount = second.document.trains.count
    first.addTrain()
    #expect(first.document.trains.count == originalCount + 1)
    #expect(second.document.trains.count == originalCount)
    #expect(first.isDirty && !second.isDirty)
    second.updateActivePage(note: "第二窗口")
    #expect(first.activePage.note != "第二窗口")
    #expect(second.activePage.note == "第二窗口")
    first.undo()
    #expect(first.document.trains.count == originalCount)
    #expect(second.activePage.note == "第二窗口")
}

@Test @MainActor func openingFileRequiresConfirmationBeforeReplacingDirtyWindow() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-open-\(UUID().uuidString).pyetgr")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(#"{"line":{"name":"外部线路","stations":[]}}"#.utf8).write(to: url)
    let workspace = DiagramWorkspace(document: .preview)
    workspace.addTrain()
    let count = workspace.document.trains.count
    workspace.requestOpen(url)
    #expect(workspace.isOpenConfirmationPresented)
    #expect(workspace.document.trains.count == count)
    #expect(workspace.document.railway.name != "外部线路")
    workspace.cancelPendingOpen()
    #expect(workspace.pendingOpenURL == nil && !workspace.isOpenConfirmationPresented)
    #expect(workspace.document.trains.count == count)
    workspace.requestOpen(url)
    workspace.confirmOpenDiscardingChanges()
    #expect(workspace.document.railway.name == "外部线路")
    #expect(workspace.sourceURL == url && !workspace.isDirty)
}

@Test @MainActor func rejectsEmptyOrUnrelatedDocumentsWithoutReplacingWorkspace() throws {
    for invalid in [#"{}"#, #"[]"#] {
        do {
            _ = try QETRCFileDecoder.decode(Data(invalid.utf8), fallbackName: "测试")
            Issue.record("空或非对象 JSON 不应打开为运行图")
        } catch is QETRCFileDecoder.DecodeError { }
    }
    do {
        _ = try TRCExchange.decode(Data("普通文本".utf8), fallbackName: "测试")
        Issue.record("非 TRC 文本不应打开为运行图")
    } catch is TRCExchange.TRCError { }

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-invalid-\(UUID().uuidString).pyetgr")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(#"{}"#.utf8).write(to: url)
    let workspace = DiagramWorkspace(document: .preview)
    let originalTitle = workspace.document.title
    let originalCount = workspace.document.trains.count
    workspace.open(url)
    #expect(workspace.document.title == originalTitle)
    #expect(workspace.document.trains.count == originalCount)
    #expect(workspace.sourceURL == nil)
    #expect(workspace.status.contains("无法读取"))
}

@Test @MainActor func editsTypeStylesThroughStoreWithUndo() {
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [], typeStyles: ["default": .init(colorHex: "#0000FF", lineStyle: 1, lineWidth: 1.5)]))
    workspace.updateTypeStyle(named: "高速", colorHex: "#FF0000", lineStyle: 2, lineWidth: 2.5)
    #expect(workspace.document.typeStyles["高速"] == TrainTypeStyle(colorHex: "#FF0000", lineStyle: 2, lineWidth: 2.5))
    #expect(workspace.typeStyleNames.contains("高速") && workspace.typeStyleNames.contains("default"))
    workspace.undo()
    #expect(workspace.document.typeStyles["高速"] == nil)
}

@Test @MainActor func invertsConfiguredTrainLineColorsWithPagePalette() {
    let train = Train(number: "G1", category: "高速", origin: "", destination: "", color: .red, colorHex: "#123456", stops: [])
    let renderer = DiagramRenderer(railways: [], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 1, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, inverseColors: true)
    #expect(renderer.displayedColor(for: train).hexString == "#EDCBA9")
}

@Test @MainActor func respectsQtDirectionalForbidDisplaySettings() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], forbids: [
        .init(name: "综合维修", from: "甲", to: "乙", start: 60, end: 120), .init(name: "综合维修", from: "乙", to: "甲", start: 60, end: 120)
    ], forbidSettings: ["综合维修": .init(different: true, downShow: true, upShow: false)])
    let renderer = DiagramRenderer(railways: [railway], trains: [], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 3, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.isForbidDisplayed(railway.forbids[0], on: railway))
    #expect(!renderer.isForbidDisplayed(railway.forbids[1], on: railway))
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    workspace.updateForbidDisplaySettings(named: "综合维修", upShow: true)
    #expect(workspace.activeRailway.forbidSettings["综合维修"]?.upShow == true)
    workspace.undo()
    #expect(workspace.activeRailway.forbidSettings["综合维修"]?.upShow == false)
}

@Test @MainActor func rendersCrossMidnightPageUsingConfiguredPeriod() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "N1", category: "夜行", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 1_410, departure: 1_410), .init(station: "乙", arrival: 60, departure: 60)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 20, endHour: 4, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.chartWidth == 1_342)
    #expect(renderer.nearestTrain(to: CGPoint(x: 742, y: 72)) == train.id)
}

@Test @MainActor func respectsMaximumPassedStationsWhenRenderingAndHitTesting() {
    let railway = Railway(name: "测试", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20), .init(name: "丁", kilometer: 30)
    ])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "丁", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "丁", arrival: 540, departure: 540)])
    let strict = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 1, secondsPerPixel: 25, periodHours: 24)
    #expect(strict.resolvedLineSegments(for: train).isEmpty)
    #expect(strict.nearestTrain(to: CGPoint(x: 199, y: 109)) == nil)

    let permissive = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 2, secondsPerPixel: 25, periodHours: 24)
    #expect(permissive.resolvedLineSegments(for: train).count == 1)
    #expect(permissive.nearestTrain(to: CGPoint(x: 199, y: 109)) == train.id)
}

@Test func automaticBindingCountsUnboundTimetableStopsLikeQt() {
    let railway = Railway(name: "测试", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10),
        .init(name: "丙", kilometer: 20), .init(name: "丁", kilometer: 30)
    ])
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "丁", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "支线站", arrival: 510, departure: 510),
                              .init(station: "丁", arrival: 540, departure: 540)])
    let strict = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                 scale: 1, startHour: 8, endHour: 10, maxPassedStations: 2,
                                 secondsPerPixel: 25, periodHours: 24)
    #expect(strict.resolvedLineSegments(for: train).isEmpty)
    let permissive = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                     scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3,
                                     secondsPerPixel: 25, periodHours: 24)
    #expect(permissive.resolvedLineSegments(for: train).count == 1)
}

@Test func automaticBindingCountsCoincidentRailwayStations() {
    // Different stations can share a mileage coefficient. Qt counts station
    // table entries, not distinct rendered y-coordinates.
    let railway = Railway(name: "测试", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 0),
        .init(name: "丙", kilometer: 1)
    ])
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "丙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "丙", arrival: 490, departure: 490)])
    let strict = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                 scale: 1, startHour: 8, endHour: 9, maxPassedStations: 0,
                                 secondsPerPixel: 25, periodHours: 24)
    #expect(strict.resolvedLineSegments(for: train).isEmpty)
    let permissive = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                     scale: 1, startHour: 8, endHour: 9, maxPassedStations: 1,
                                     secondsPerPixel: 25, periodHours: 24)
    #expect(permissive.resolvedLineSegments(for: train).count == 1)
}

@Test func neverConnectsIndependentRailwaysAcrossPageGap() {
    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "接轨", kilometer: 10)])
    let second = Railway(name: "乙线", stations: [.init(name: "丙", kilometer: 0), .init(name: "丁", kilometer: 10)])
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "丁", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "接轨", arrival: 490, departure: 490),
                              .init(station: "丙", arrival: 500, departure: 500),
                              .init(station: "丁", arrival: 510, departure: 510)])
    let renderer = DiagramRenderer(railways: [first, second], trains: [train], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.resolvedLineSegments(for: train).map { $0.map { $0.stop.station } } == [["甲", "接轨"], ["丙", "丁"]])
}

@Test func splitsAutomaticLineAtDirectionReversalLikeQt() {
    let railway = Railway(name: "折返线", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)
    ])
    let train = Train(number: "G1", category: "测试", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480),
                              .init(station: "丙", arrival: 500, departure: 505),
                              .init(station: "乙", arrival: 520, departure: 520)])
    let renderer = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.resolvedLineSegments(for: train).map { $0.map { $0.stop.station } } == [["甲", "丙"], ["丙", "乙"]])
}

@Test @MainActor func negativeAutomaticBindingLimitStillRendersExplicitPaths() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let noPath = DiagramRenderer(railways: [railway], trains: [train], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: -1, secondsPerPixel: 25, periodHours: 24)
    #expect(noPath.resolvedLineSegments(for: train).isEmpty)

    let path = TrainPath(name: "显式径路", note: "", startStation: "甲", segments: [.init(railwayName: "测试", endStation: "乙")], trainNumbers: ["G1"], valid: true)
    let explicitPath = DiagramRenderer(railways: [railway], trains: [train], paths: [path], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: -1, secondsPerPixel: 25, periodHours: 24)
    #expect(explicitPath.resolvedLineSegments(for: train).count == 1)
    #expect(explicitPath.nearestTrain(to: CGPoint(x: 164, y: 72)) == train.id)
}

@Test func importsRealLegacySampleWhenAvailable() throws {
    let testFile = URL(fileURLWithPath: #filePath)
    let root = testFile.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let sample = root.appendingPathComponent("legacy-mac/sample.pyetgr")
    guard FileManager.default.fileExists(atPath: sample.path) else { return }
    let document = try QETRCFileDecoder.decode(Data(contentsOf: sample), fallbackName: "sample")
    #expect(document.railway.stations.count >= 10)
    #expect(document.trains.count >= 10)
    #expect(!document.pages.isEmpty)
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document), fallbackName: "roundtrip")
    #expect(restored.railway.stations.count == document.railway.stations.count)
    #expect(restored.trains.count == document.trains.count)
}

@Test func preservesTrainLineColor() throws {
    let json = ##"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["G1","",""],"passenger":0,"custom_train_property":"keep","UI":{"Color":"#123456"},"timetable":[]}]}"##
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let encoded = try QETRCFileEncoder.encode(document)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let train = (root["trains"] as! [[String: Any]])[0]
    #expect((train["UI"] as? [String: Any])?["Color"] as? String == "#123456")
    #expect(train["passenger"] as? Int == 0)
    #expect(train["custom_train_property"] as? String == "keep")
}

@Test func preservesTrainPassengerProperty() throws {
    let json = #"{"line":{"name":"测试","stations":[]},"trains":[{"checi":["X1"],"passenger":0,"timetable":[]}]}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    #expect(document.trains[0].passenger == 0)
    let encoded = try QETRCFileEncoder.encode(document, pretty: false)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    #expect(((root["trains"] as! [[String: Any]])[0]["passenger"] as? Int) == 0)
}

@Test func encodesNativeTrainColor() {
    let color = Color(red: 0.25, green: 0.5, blue: 0.75)
    #expect(color.hexString == "#4080BF")
    #expect(Color.red.hexString.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil)
}

@Test func preservesStationAttributes() throws {
    let json = #"{"line":{"name":"测试","stations":[{"zhanming":"甲","licheng":0,"tracks":["1","2"],"passenger":false,"freight":true,"dengji":2,"counter":99.5,"show":false,"prevSingle":true,"direction":3}]}}"#
    let document = try QETRCFileDecoder.decode(Data(json.utf8), fallbackName: "测试")
    let encoded = try QETRCFileEncoder.encode(document)
    let root = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let line = root["line"] as! [String: Any]
    let station = (line["stations"] as! [[String: Any]])[0]
    #expect(station["tracks"] as? [String] == ["1", "2"])
    #expect(station["passenger"] as? Bool == false)
    #expect(station["freight"] as? Bool == true)
    #expect(station["dengji"] as? Int == 2 && station["counter"] as? Double == 99.5 && station["show"] as? Bool == false && station["prevSingle"] as? Bool == true)
    #expect(station["direction"] as? Int == 3)
}

@Test func appliesBatchTrainOperations() {
    let train = Train(number: "D123", category: "", origin: "", destination: "", color: .blue,
                      stops: [.init(station: "甲", arrival: 100, departure: 101), .init(station: "乙", arrival: 130, departure: 130)])
    var trains = [train]
    TrainOperations.inferCategories(trains: &trains)
    #expect(trains[0].category == "动车")
    TrainOperations.shift(trains: &trains, identifiers: [], by: 10)
    #expect(trains[0].stops[0].arrival == 110)
    TrainOperations.resetTerminals(trains: &trains)
    #expect(trains[0].origin == "甲" && trains[0].destination == "乙")
}

@Test @MainActor func filtersAndShiftsMatchingTrains() {
    var first = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 100)])
    first.tags = ["重点"]
    let second = Train(number: "K1", category: "快速", origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 100, departure: 100)])
    let document = DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second])
    let workspace = DiagramWorkspace(document: document)
    workspace.activeTags = ["重点"]
    #expect(workspace.filteredTrains.map(\.number) == ["G1"])
    workspace.shiftFilteredTrains(by: 5)
    #expect(workspace.document.trains[0].stops[0].departure == 105)
    #expect(workspace.document.trains[1].stops[0].departure == 100)
    workspace.addTagToFilteredTrains("已审")
    #expect(workspace.document.trains[0].tags.contains("已审") && !workspace.document.trains[1].tags.contains("已审"))
}

@Test @MainActor func batchSetsCategoryForFilteredTrains() {
    let first = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, stops: [])
    let second = Train(number: "K2", category: "", origin: "甲", destination: "乙", color: .red, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.searchText = "G"
    workspace.setCategoryForFilteredTrains("高速")
    #expect(workspace.document.trains.map(\.category) == ["高速", ""])
}

@Test @MainActor func batchSetsVisibilityOnlyForFilteredTrains() {
    let first = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, visible: true, stops: [])
    let second = Train(number: "K2", category: "", origin: "甲", destination: "乙", color: .red, visible: true, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.searchText = "G"
    workspace.setVisibilityForFilteredTrains(false)
    #expect(workspace.document.trains.map(\.visible) == [false, true])
}

@Test @MainActor func batchSetsPenOnlyForFilteredTrains() {
    let first = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, lineWidth: 1, lineStyle: 1, stops: [])
    let second = Train(number: "K2", category: "", origin: "甲", destination: "乙", color: .red, lineWidth: 1, lineStyle: 1, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.searchText = "G"
    workspace.setPenForFilteredTrains(width: 2.5, style: 4, color: .green)
    #expect(workspace.document.trains[0].lineWidth == 2.5 && workspace.document.trains[0].lineStyle == 4 && workspace.document.trains[0].colorHex == Color.green.hexString)
    #expect(workspace.document.trains[1].lineWidth == 1 && workspace.document.trains[1].lineStyle == 1 && workspace.document.trains[1].colorHex == nil)
}

@Test @MainActor func batchResetsPenOnlyForFilteredTrains() {
    let first = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, lineWidth: 2, lineStyle: 4, stops: [])
    let second = Train(number: "K2", category: "", origin: "甲", destination: "乙", color: .red, lineWidth: 3, lineStyle: 2, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.searchText = "G"
    workspace.resetPenForFilteredTrains()
    #expect(workspace.document.trains[0].lineWidth == 0 && workspace.document.trains[0].lineStyle == 1)
    #expect(workspace.document.trains[1].lineWidth == 3 && workspace.document.trains[1].lineStyle == 2)
}

@Test @MainActor func batchRemovesTagOnlyFromFilteredTrains() {
    let first = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, stops: [], tags: ["重点", "保留"])
    let second = Train(number: "K2", category: "", origin: "甲", destination: "乙", color: .red, stops: [], tags: ["重点"])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second]))
    workspace.searchText = "G"
    workspace.removeTagFromFilteredTrains("重点")
    #expect(workspace.document.trains[0].tags == ["保留"])
    #expect(workspace.document.trains[1].tags == ["重点"])
}

@Test @MainActor func duplicatesSelectedTrainWithOffset() {
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 100)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.selectedTrainID = train.id
    workspace.duplicateSelectedTrain(offset: 7)
    #expect(workspace.document.trains.count == 2)
    #expect(workspace.document.trains[1].number == "G1-副本")
    #expect(workspace.document.trains[1].stops[0].departure == 107)
}

@Test @MainActor func batchCopiesFilteredTrainsWithDistinctNumbersAndOperationalFields() {
    let freight = Train(number: "X1", category: "货运", passenger: 0, origin: "甲", destination: "乙", color: .orange,
                        colorHex: "#F00", lineWidth: 2, lineStyle: 2, visible: false,
                        stops: [.init(station: "甲", arrival: 60, departure: 65, business: true, track: "3", note: "装卸")], tags: ["重点"])
    let passenger = Train(number: "G2", category: "高速", passenger: 1, origin: "甲", destination: "乙", color: .blue,
                          stops: [.init(station: "乙", arrival: 100, departure: 100)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [freight, passenger]))
    workspace.activeCategories = ["货运"]
    #expect(workspace.duplicateFilteredTrains(offset: -10) == 1)
    let copy = workspace.document.trains[2]
    #expect(copy.number == "X1-副本")
    #expect(copy.passenger == 0 && copy.visible == false)
    #expect(copy.lineWidth == 2 && copy.lineStyle == 2 && copy.colorHex == "#F00")
    #expect(copy.stops[0] == .init(station: "甲", arrival: 50, departure: 55, business: true, track: "3", note: "装卸"))
    #expect(copy.tags == ["重点"])
    workspace.activeCategories.removeAll()
    #expect(workspace.duplicateFilteredTrains(offset: 0) == 3)
    #expect(Set(workspace.document.trains.map(\.number)).count == workspace.document.trains.count)
}

@Test @MainActor func splitsTrainAndUpdatesRoutingAndPathReferences() {
    let train = Train(number: "G1", category: "高速", passenger: 1, origin: "甲", destination: "丁", color: .blue,
                      stops: [
                        .init(station: "甲", arrival: 60, departure: 65, business: true),
                        .init(station: "乙", arrival: 90, departure: 95, track: "2"),
                        .init(station: "丙", arrival: 120, departure: 125, note: "交接"),
                        .init(station: "丁", arrival: 160, departure: 160)
                      ], tags: ["重点"])
    let routing = TrainRouting(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false)])
    let path = TrainPath(name: "径路", note: "", trainNumbers: ["G1"], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train], routings: [routing], paths: [path]))
    workspace.selectedTrainID = train.id
    #expect(workspace.splitSelectedTrain(after: 1))
    #expect(workspace.document.trains.map(\.number) == ["G1", "G1-续"])
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "乙"])
    #expect(workspace.document.trains[1].stops.map(\.station) == ["丙", "丁"])
    #expect(workspace.document.trains[0].stops.last?.arrival == workspace.document.trains[0].stops.last?.departure)
    #expect(workspace.document.trains[1].stops.first?.arrival == workspace.document.trains[1].stops.first?.departure)
    #expect(workspace.document.trains[1].stops.first?.note == "交接")
    #expect(workspace.document.routings[0].entries.map(\.trainNumber) == ["G1", "G1-续"])
    #expect(workspace.document.paths[0].trainNumbers.isEmpty) // Qt RemoveSingleTrain clears old path assignments.
    #expect(workspace.document.trains[1].tags == ["重点"])
}

@Test @MainActor func mergesTrainsAndCoalescesHandoverReferences() {
    let first = Train(number: "G1", category: "高速", passenger: 1, origin: "甲", destination: "乙", color: .blue,
                      stops: [.init(station: "甲", arrival: 60, departure: 65), .init(station: "乙", arrival: 100, departure: 105, business: true, note: "前段")], tags: ["甲"])
    let second = Train(number: "G2", category: "高速", passenger: 1, origin: "乙", destination: "丙", color: .blue,
                       stops: [.init(station: "乙", arrival: 110, departure: 115, track: "3", note: "后段"), .init(station: "丙", arrival: 150, departure: 150)], tags: ["乙"])
    let routing = TrainRouting(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false), .init(trainNumber: "G2", link: true, virtual: false)])
    let path = TrainPath(name: "径路", note: "", trainNumbers: ["G1", "G2"], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [first, second], routings: [routing], paths: [path]))
    workspace.selectedTrainID = first.id
    #expect(workspace.mergeSelectedTrain(with: second.id))
    #expect(workspace.document.trains.count == 1)
    let merged = workspace.document.trains[0]
    #expect(merged.number == "G1" && merged.stops.map(\.station) == ["甲", "乙", "丙"])
    #expect(merged.stops[1].departure == 115 && merged.stops[1].business && merged.stops[1].track == "3")
    #expect(merged.stops[1].note == "前段；后段")
    #expect(merged.tags == ["乙", "甲"])
    #expect(workspace.document.routings[0].entries.map(\.trainNumber) == ["G1"])
    #expect(workspace.document.paths[0].trainNumbers.isEmpty) // Qt RemoveTrains + AddNewTrain does not inherit paths.
}

@Test @MainActor func duplicatesAndReversesPathWithSegmentRulers() {
    let railwayA = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0, direction: 3), .init(name: "乙", kilometer: 10, direction: 3)])
    let railwayB = Railway(name: "乙线", stations: [.init(name: "乙", kilometer: 0, direction: 3), .init(name: "丙", kilometer: 20, direction: 3)])
    let path = TrainPath(name: "甲丙", note: "测试", startStation: "甲",
                         segments: [.init(railwayName: "甲线", endStation: "乙", direction: 0, mileage: 10), .init(railwayName: "乙线", endStation: "丙", direction: 1, mileage: 20)],
                         rulers: [.init(name: "客车", rulerNames: ["甲标尺", "乙标尺"])], trainNumbers: ["G1"], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railwayA, railwayB], pages: [], trains: [], paths: [path]))
    workspace.duplicatePath(at: 0)
    #expect(workspace.document.paths[1].name == "甲丙 副本")
    #expect(workspace.document.paths[1].trainNumbers == ["G1"])
    #expect(workspace.document.paths[1].segments[0].id != path.segments[0].id)
    #expect(workspace.addReversePath(for: 0))
    let reverse = workspace.document.paths[1]
    #expect(reverse.name == "甲丙 反向")
    #expect(reverse.startStation == "丙")
    #expect(reverse.segments.map(\.endStation) == ["乙", "甲"])
    #expect(reverse.segments.map(\.direction) == [0, 1])
    #expect(reverse.rulers[0].rulerNames == ["乙标尺", "甲标尺"])
    #expect(reverse.trainNumbers.isEmpty)
}

@Test @MainActor func editsTrainStopOrderAndTerminals() {
    let train = Train(number: "G1", category: "", origin: "甲", destination: "丙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 10), .init(station: "丙", arrival: 20, departure: 20)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.moveStop(in: train.id, from: 1, by: 1)
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "丙", "乙"])
    #expect(workspace.document.trains[0].destination == "乙")
    workspace.removeStop(from: train.id, at: 0)
    #expect(workspace.document.trains[0].origin == "丙")
}

@Test @MainActor func shiftsAnIndividualTimetableStop() {
    let train = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 100, departure: 101), .init(station: "乙", arrival: 120, departure: 121)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [train]))
    workspace.shiftStop(train.id, 1, by: 4)
    #expect(workspace.document.trains[0].stops[0].departure == 101)
    #expect(workspace.document.trains[0].stops[1].arrival == 124 && workspace.document.trains[0].stops[1].departure == 125)
}

@Test @MainActor func editsStationOrder() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    workspace.moveStation(from: 1, by: -1)
    #expect(workspace.activeRailway.stations.map(\.name) == ["乙", "甲"])
    workspace.removeStation(at: 1)
    #expect(workspace.activeRailway.stations.map(\.name) == ["乙"])
}

@Test @MainActor func renamesStationAndSynchronizesOperationalReferences() {
    let railway = Railway(
        name: "甲线",
        stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)],
        rulers: [.init(name: "客车", intervals: [.init(from: "甲", to: "乙", runtime: 100, startAllowance: 0, stopAllowance: 0)])],
        forbids: [.init(name: "检修", from: "甲", to: "乙", start: 0, end: 60)]
    )
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 60, departure: 60)])
    let path = TrainPath(name: "径路", note: "", startStation: "甲", segments: [.init(railwayName: "甲线", endStation: "乙")], trainNumbers: [], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "图", railwayNames: ["甲线"])], trains: [train], paths: [path]))
    workspace.renameStation(at: 1, to: "新乙")
    #expect(workspace.activeRailway.stations.map(\.name) == ["甲", "新乙"])
    #expect(workspace.activeRailway.rulers[0].intervals[0].to == "新乙")
    #expect(workspace.activeRailway.forbids[0].to == "新乙")
    #expect(workspace.document.trains[0].destination == "乙")
    #expect(workspace.document.trains[0].stops.map(\.station) == ["甲", "乙"])
    #expect(workspace.document.paths[0].segments[0].endStation == "乙")
    #expect(workspace.isDirty)
}

@Test @MainActor func preventsRemovingStationWithLiveReferences() {
    let railway = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], rulers: [.init(name: "客车", intervals: [.init(from: "甲", to: "乙", runtime: 60, startAllowance: 0, stopAllowance: 0)])])
    let train = Train(number: "G1", category: "", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 60, departure: 60)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "图", railwayNames: ["甲线"])], trains: [train]))
    #expect(!workspace.removeStation(at: 0))
    #expect(workspace.activeRailway.stations.map(\.name) == ["甲", "乙"])
    #expect(workspace.status.contains("列车时刻表") && workspace.status.contains("标尺"))
    workspace.document.trains.removeAll()
    workspace.document.railways[0].rulers.removeAll()
    #expect(workspace.removeStation(at: 0))
    #expect(workspace.activeRailway.stations.map(\.name) == ["乙"])
}

@Test @MainActor func editsRulerIntervals() {
    let railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], rulers: [.init(name: "标尺", intervals: [])])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    workspace.addRulerInterval(at: 0)
    #expect(workspace.activeRailway.rulers[0].intervals.first?.from == "甲")
    workspace.removeRulerInterval(rulerIndex: 0, intervalIndex: 0)
    #expect(workspace.activeRailway.rulers[0].intervals.isEmpty)
}

@Test @MainActor func duplicatesRulerWithIntervals() {
    let ruler = Ruler(name: "基准", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 20, stopAllowance: 30)], different: false)
    let railway = Railway(name: "测试", stations: [], rulers: [ruler])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    workspace.duplicateRuler(at: 0)
    #expect(workspace.activeRailway.rulers.count == 2)
    #expect(workspace.activeRailway.rulers[1].name == "基准 副本")
    #expect(workspace.activeRailway.rulers[1].intervals == ruler.intervals)
    #expect(workspace.activeRailway.rulers[1].different == false)
}

@Test @MainActor func editsRulerMetadataAndIntervalsThroughStoreWithUndo() {
    let interval = RulerInterval(from: "甲", to: "乙", runtime: 600, startAllowance: 20, stopAllowance: 30)
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)],
                          rulers: [.init(name: "旧标尺", intervals: [interval])], ordinateRulerName: "旧标尺")
    let path = TrainPath(name: "径路", note: "", startStation: "甲",
                         segments: [.init(railwayName: "测试线", endStation: "乙")],
                         rulers: [.init(name: "径路标尺", rulerNames: ["旧标尺"])],
                         trainNumbers: [], valid: true)
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [],
                                                               trains: [], paths: [path]))
    workspace.updateRuler(at: 0, name: "新标尺", different: false)
    #expect(workspace.activeRailway.rulers[0].name == "新标尺")
    #expect(workspace.activeRailway.rulers[0].different == false)
    #expect(workspace.activeRailway.ordinateRulerName == "新标尺")
    #expect(workspace.document.paths[0].rulers[0].rulerNames == ["新标尺"])
    #expect(workspace.isDirty)
    var updated = interval
    updated.runtime = 720
    workspace.updateRulerInterval(rulerIndex: 0, intervalIndex: 0, to: updated)
    #expect(workspace.activeRailway.rulers[0].intervals[0].runtime == 720)
    workspace.undo()
    #expect(workspace.activeRailway.rulers[0].intervals[0].runtime == 600)
    workspace.undo()
    #expect(workspace.activeRailway.rulers[0].name == "旧标尺")
    #expect(workspace.activeRailway.ordinateRulerName == "旧标尺")
    #expect(workspace.document.paths[0].rulers[0].rulerNames == ["旧标尺"])
}

@Test @MainActor func removesRuler() {
    let railway = Railway(name: "测试", stations: [], rulers: [.init(name: "甲", intervals: []), .init(name: "乙", intervals: [])])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    workspace.removeRuler(at: 0)
    #expect(workspace.activeRailway.rulers.map(\.name) == ["乙"])
}

@Test @MainActor func mergesRulerIntervalsWithOptionalOverwrite() {
    let target = Ruler(name: "目标", intervals: [.init(from: "甲", to: "乙", runtime: 0, startAllowance: 10, stopAllowance: 0)])
    let source = Ruler(name: "来源", intervals: [.init(from: "甲", to: "乙", runtime: 100, startAllowance: 20, stopAllowance: 30), .init(from: "乙", to: "丙", runtime: 200, startAllowance: 0, stopAllowance: 0)])
    let railway = Railway(name: "测试", stations: [], rulers: [target, source])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [], trains: []))
    #expect(workspace.mergeRuler(targetIndex: 0, sourceIndex: 1, overwrite: false) == 2)
    #expect(workspace.activeRailway.rulers[0].intervals[0] == .init(from: "甲", to: "乙", runtime: 100, startAllowance: 10, stopAllowance: 30))
    #expect(workspace.activeRailway.rulers[0].intervals[1] == .init(from: "乙", to: "丙", runtime: 200, startAllowance: 0, stopAllowance: 0))
    #expect(workspace.mergeRuler(targetIndex: 0, sourceIndex: 1, overwrite: true) == 1)
    #expect(workspace.activeRailway.rulers[0].intervals[0].startAllowance == 20)
}

@Test @MainActor func removesPagesRoutingsAndPaths() {
    let document = DiagramDocument(title: "测试", railways: [], pages: [.init(name: "一", railwayNames: []), .init(name: "二", railwayNames: [])], trains: [], routings: [.init(name: "交路", model: "", owner: "", note: "", entries: [])], paths: [.init(name: "径路", note: "", trainNumbers: [], valid: true)])
    let workspace = DiagramWorkspace(document: document)
    workspace.removeActivePage(); workspace.removeRouting(at: 0); workspace.removePath(at: 0)
    #expect(workspace.document.pages.count == 1)
    #expect(workspace.document.routings.isEmpty && workspace.document.paths.isEmpty)
}

@Test @MainActor func mergesRoutingEntriesAndRemovesSourceRouting() {
    let first = TrainRouting(name: "主交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G1", link: true, virtual: false), .init(trainNumber: "G2", link: false, virtual: false)])
    let second = TrainRouting(name: "支交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "D1", link: true, virtual: true)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [], routings: [first, second]))
    #expect(workspace.mergeRouting(targetIndex: 0, sourceIndex: 1, insertAt: 1))
    #expect(workspace.document.routings.count == 1)
    #expect(workspace.document.routings[0].entries.map(\.trainNumber) == ["G1", "D1", "G2"])
    #expect(workspace.document.routings[0].entries[1].virtual)
}

@Test @MainActor func duplicatesActivePageConfiguration() {
    var page = DiagramPage(name: "工作图", railwayNames: ["甲线"], startHour: 6, endHour: 18)
    page.gridColorHex = "#13579B"; page.inverseColors = true; page.linkLineLabelType = 2; page.linkLineColor = 1; page.validWidth = 8; page.trainNameMarkStyle = 1; page.pixelsPerKilometer = 7; page.secondsPerPixelY = 9
    let document = DiagramDocument(title: "测试", railways: [], pages: [page], trains: [])
    let workspace = DiagramWorkspace(document: document)
    workspace.duplicateActivePage()
    #expect(workspace.document.pages.count == 2)
    #expect(workspace.activePage.name == "工作图 副本")
    #expect(workspace.activePage.railwayNames == ["甲线"] && workspace.activePage.startHour == 6 && workspace.activePage.endHour == 18)
    #expect(workspace.activePage.gridColorHex == "#13579B" && workspace.activePage.inverseColors)
    #expect(workspace.activePage.linkLineLabelType == 2 && workspace.activePage.linkLineColor == 1)
    #expect(workspace.activePage.validWidth == 8 && workspace.activePage.trainNameMarkStyle == 1)
    #expect(workspace.activePage.pixelsPerKilometer == 7 && workspace.activePage.secondsPerPixelY == 9)
}

@Test @MainActor func exportProjectionsRetainCompleteActivePageConfiguration() {
    let first = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let second = Railway(name: "乙线", stations: [.init(name: "丙", kilometer: 0), .init(name: "丁", kilometer: 10)])
    var page = DiagramPage(name: "彩色图", railwayNames: ["甲线", "乙线"], startHour: 5, endHour: 23)
    page.secondsPerPixel = 15; page.dashSecondLevelVerticalLines = true
    page.gridColorHex = "#102030"; page.textColorHex = "#405060"; page.backgroundColorHex = "#708090"; page.inverseColors = true
    page.showLineInStation = false; page.showFullTrainName = true; page.showTimeMark = 2; page.showStationLevel = 3; page.boldLineLevel = 1
    page.linkLineLabelType = 2; page.linkLineColor = 1
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [first, second], pages: [page], trains: []))
    let pageProjection = workspace.activePageExportDocument().pages[0]
    let railwayProjection = workspace.activeRailwayExportDocument().pages[0]
    #expect(pageProjection.railwayNames == ["甲线", "乙线"] && pageProjection.startHour == 5 && pageProjection.endHour == 23)
    #expect(pageProjection.gridColorHex == "#102030" && pageProjection.inverseColors)
    #expect(pageProjection.linkLineLabelType == 2 && pageProjection.linkLineColor == 1)
    #expect(railwayProjection.railwayNames == ["甲线"])
    #expect(railwayProjection.secondsPerPixel == 15 && railwayProjection.dashSecondLevelVerticalLines)
    #expect(railwayProjection.gridColorHex == "#102030" && railwayProjection.textColorHex == "#405060")
    #expect(railwayProjection.backgroundColorHex == "#708090" && railwayProjection.inverseColors)
    #expect(!railwayProjection.showLineInStation && railwayProjection.showFullTrainName && railwayProjection.showTimeMark == 2)
    #expect(railwayProjection.linkLineLabelType == 2 && railwayProjection.linkLineColor == 1)
}

@Test @MainActor func addsAndRemovesRailways() {
    let document = DiagramDocument(title: "测试", railways: [.init(name: "甲线", stations: [])], pages: [.init(name: "默认", railwayNames: ["甲线"])], trains: [])
    let workspace = DiagramWorkspace(document: document)
    workspace.addRailway()
    #expect(workspace.document.railways.count == 2)
    #expect(workspace.document.pages[0].railwayNames.count == 2)
    workspace.removeActiveRailway()
    #expect(workspace.document.railways.count == 1)
}

@Test @MainActor func duplicatesActiveRailwayAsIndependentBaseline() {
    let original = Railway(
        name: "甲线",
        stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)],
        rulers: [.init(name: "客车", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 30, stopAllowance: 40)])],
        forbids: [.init(name: "检修", from: "甲", to: "乙", start: 60, end: 120)]
    )
    let document = DiagramDocument(
        title: "测试",
        railways: [original],
        pages: [.init(name: "甲图", railwayNames: ["甲线"]), .init(name: "乙图", railwayNames: [])],
        trains: []
    )
    let workspace = DiagramWorkspace(document: document)
    workspace.duplicateActiveRailway()
    let copy = workspace.document.railways[1]
    #expect(copy.name == "甲线 基线副本")
    #expect(copy.stations.map(\.name) == original.stations.map(\.name))
    #expect(copy.stations.map(\.kilometer) == original.stations.map(\.kilometer))
    #expect(copy.rulers.first?.intervals == original.rulers.first?.intervals)
    #expect(copy.forbids.count == original.forbids.count)
    #expect(copy.forbids.first?.name == original.forbids.first?.name)
    #expect(copy.forbids.first?.from == original.forbids.first?.from)
    #expect(copy.forbids.first?.to == original.forbids.first?.to)
    #expect(copy.forbids.first?.start == original.forbids.first?.start)
    #expect(copy.forbids.first?.end == original.forbids.first?.end)
    #expect(copy.rulers.first?.id != original.rulers.first?.id)
    #expect(copy.forbids.first?.id != original.forbids.first?.id)
    #expect(workspace.document.pages[0].railwayNames == ["甲线", "甲线 基线副本"])
    #expect(workspace.document.pages[1].railwayNames.isEmpty)
    workspace.document.railways[1].stations[0].name = "改名站"
    #expect(workspace.document.railways[0].stations[0].name == "甲")
}

@Test @MainActor func selectsAndRenamesRailwayAcrossPageAndPathReferences() {
    let document = DiagramDocument(
        title: "测试",
        railways: [.init(name: "甲线", stations: []), .init(name: "乙线", stations: [])],
        pages: [.init(name: "工作图", railwayNames: ["甲线", "乙线"])],
        trains: [],
        paths: [.init(name: "径路", note: "", segments: [.init(railwayName: "乙线", endStation: "终点")], trainNumbers: [], valid: true)]
    )
    let workspace = DiagramWorkspace(document: document)
    workspace.selectedRailwayName = "乙线"
    #expect(workspace.activeRailway.name == "乙线")
    workspace.renameActiveRailway(to: "乙线新名")
    #expect(workspace.document.railways.map(\.name) == ["甲线", "乙线新名"])
    #expect(workspace.document.pages[0].railwayNames == ["甲线", "乙线新名"])
    #expect(workspace.document.paths[0].segments[0].railwayName == "乙线新名")
    #expect(workspace.selectedRailwayName == "乙线新名")
}

@Test @MainActor func selectsOrdinateRulerThroughStoreWithUndo() {
    let document = DiagramDocument(title: "测试",
                                   railways: [.init(name: "甲线", stations: [], rulers: [.init(name: "排图", intervals: [])])],
                                   pages: [.init(name: "工作图", railwayNames: ["甲线"])], trains: [])
    let workspace = DiagramWorkspace(document: document)
    workspace.setActiveOrdinateRuler("排图")
    #expect(workspace.activeRailway.ordinateRulerName == "排图")
    workspace.undo()
    #expect(workspace.activeRailway.ordinateRulerName == nil)
}

@Test @MainActor func editsActivePageRailwayMembershipWithUndoState() {
    let document = DiagramDocument(title: "测试", railways: [.init(name: "甲线", stations: []), .init(name: "乙线", stations: [])], pages: [.init(name: "工作图", railwayNames: ["甲线"])], trains: [])
    let workspace = DiagramWorkspace(document: document)
    workspace.setRailway("乙线", includedInActivePage: true)
    #expect(workspace.document.pages[0].railwayNames == ["甲线", "乙线"])
    #expect(workspace.selectedRailwayName == "乙线")
    #expect(workspace.isDirty)
    workspace.setRailway("乙线", includedInActivePage: false)
    #expect(workspace.document.pages[0].railwayNames == ["甲线"])
    #expect(workspace.selectedRailwayName == nil)
    workspace.setRailway("甲线", includedInActivePage: false)
    #expect(workspace.document.pages[0].railwayNames == ["甲线"])
    #expect(workspace.status == "运行图页面至少需要显示一条线路")
}

@Test @MainActor func reversesRailwayWithOperationalMetadata() {
    let railway = Railway(
        name: "甲线",
        stations: [
            .init(name: "甲", kilometer: 0, counter: 0, prevSingle: false, direction: 1),
            .init(name: "乙", kilometer: 40, counter: 60, prevSingle: true, direction: 3),
            .init(name: "丙", kilometer: 100, counter: 100, prevSingle: false, direction: 2)
        ],
        rulers: [.init(name: "客车", intervals: [.init(from: "甲", to: "乙", runtime: 100, startAllowance: 1, stopAllowance: 2), .init(from: "乙", to: "丙", runtime: 200, startAllowance: 3, stopAllowance: 4)])],
        forbids: [.init(name: "检修", from: "甲", to: "丙", start: 10, end: 20)]
    )
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [railway], pages: [.init(name: "工作图", railwayNames: ["甲线"])], trains: []))
    workspace.reverseActiveRailway()
    let reversed = workspace.activeRailway
    #expect(reversed.stations.map(\.name) == ["丙", "乙", "甲"])
    #expect(reversed.stations.map(\.kilometer) == [0, 40, 100])
    #expect(reversed.stations.map(\.counter) == [0, 60, 100])
    #expect(reversed.stations.map(\.direction) == [1, 3, 2])
    #expect(reversed.stations.map(\.prevSingle) == [false, false, true])
    #expect(reversed.rulers[0].intervals.map { "\($0.from)-\($0.to)" } == ["丙-乙", "乙-甲"])
    #expect(reversed.forbids[0].from == "丙" && reversed.forbids[0].to == "甲")
}

@Test @MainActor func joinsRailwayBaselineWithoutConsumingSourceRailway() {
    let current = Railway(name: "甲线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)], rulers: [.init(name: "保留", intervals: [])], forbids: [.init(name: "天窗", from: "甲", to: "乙", start: 0, end: 10)])
    let source = Railway(name: "乙线", stations: [.init(name: "乙", kilometer: 0), .init(name: "丙", kilometer: 20)])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [current, source], pages: [.init(name: "图", railwayNames: ["甲线", "乙线"])], trains: []))
    #expect(workspace.joinActiveRailway(with: "乙线", placingSourceBefore: false, reverseCurrent: false))
    #expect(workspace.activeRailway.stations.map(\.name) == ["甲", "乙", "丙"])
    #expect(workspace.activeRailway.stations.map(\.kilometer) == [0, 10, 30])
    #expect(workspace.activeRailway.rulers.map(\.name) == ["保留"])
    #expect(workspace.activeRailway.forbids.map(\.name) == ["天窗"])
    #expect(workspace.document.railways.count == 2 && workspace.document.railways[1].stations.map(\.name) == ["乙", "丙"])
}

@Test @MainActor func mergesOnlyNewRailways() {
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [.init(name: "甲线", stations: [])], pages: [.init(name: "默认", railwayNames: ["甲线"])], trains: []))
    #expect(workspace.mergeRailways([.init(name: "甲线", stations: []), .init(name: "乙线", stations: [])]) == 1)
    #expect(workspace.document.railways.map(\.name) == ["甲线", "乙线"])
    #expect(workspace.document.pages[0].railwayNames.contains("乙线"))
}

@Test @MainActor func importsAndReplacesTrainsByNumber() {
    let old = Train(number: "G1", category: "旧", origin: "甲", destination: "乙", color: .blue, stops: [])
    let replacement = Train(number: "G1", category: "新", origin: "甲", destination: "乙", color: .red, stops: [])
    let added = Train(number: "D1", category: "动车", origin: "甲", destination: "乙", color: .green, stops: [])
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [], trains: [old]))
    #expect(workspace.mergeTrains([replacement, added]) == 2)
    #expect(workspace.document.trains.count == 2 && workspace.document.trains.first?.category == "新")
}

@Test @MainActor func selectsAllRailwaysConfiguredOnPage() {
    let document = DiagramDocument(title: "测试", railways: [.init(name: "甲线", stations: []), .init(name: "乙线", stations: [])], pages: [.init(name: "多线", railwayNames: ["甲线", "乙线"])], trains: [])
    let workspace = DiagramWorkspace(document: document)
    #expect(workspace.pageRailways.map(\.name) == ["甲线", "乙线"])
}

@Test func exportsAndImportsStationCSV() throws {
    var railway = Railway(name: "测试", stations: [.init(name: "甲", kilometer: 0, tracks: ["1", "2"], passenger: true, freight: false, level: 2, counter: 99.5, visible: false, prevSingle: true, direction: 3), .init(name: "乙", kilometer: 10.5)])
    let csv = CSVExchange.stationCSV(for: railway)
    railway.stations = []
    #expect(try CSVExchange.importStations(csv, into: &railway) == 2)
    #expect(railway.stations[1].kilometer == 10.5)
    #expect(railway.stations[0].tracks == ["1", "2"] && railway.stations[0].passenger == true && railway.stations[0].freight == false && railway.stations[0].level == 2 && railway.stations[0].counter == 99.5 && railway.stations[0].visible == false && railway.stations[0].prevSingle == true && railway.stations[0].direction == 3)
}

@Test func exportsTrainEventCSV() throws {
    let train = Train(number: "G1", category: "高速", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 482), .init(station: "乙", arrival: 500, departure: 500)])
    let csv = try CSVExchange.eventCSV(for: [train])
    #expect(csv.contains("甲,到达,08:00"))
    #expect(csv.contains("甲,出发,08:02"))
}

@Test @MainActor func roundTripsQtSideBarVisibilityAndUsesPassengerFreightCounts() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 12)], rulers: [.init(name: "标尺", intervals: [.init(from: "甲", to: "乙", runtime: 305, startAllowance: 0, stopAllowance: 0)])], ordinateRulerName: "标尺")
    let passenger = Train(number: "G1", category: "客车", passenger: 1, origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 0, departure: 0), .init(station: "乙", arrival: 10, departure: 10)])
    let freight = Train(number: "X1", category: "货车", passenger: 0, origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 20, departure: 20), .init(station: "乙", arrival: 32, departure: 32)])
    var page = DiagramPage(name: "图", railwayNames: ["测试线"])
    page.showRulerBar = false; page.showMileBar = false; page.showCountBar = true
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [page], trains: [passenger, freight])
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document, pretty: false), fallbackName: "回退")
    #expect(!restored.pages[0].showRulerBar && !restored.pages[0].showMileBar && restored.pages[0].showCountBar)

    let renderer = DiagramRenderer(railways: [railway], trains: [passenger, freight], paths: [], selectedTrainID: nil, scale: 1, startHour: 0, endHour: 2, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24)
    let row = try #require(renderer.intervalBarRows().first)
    #expect(row.passenger == 1 && row.freight == 1 && row.rulerSeconds == 305)
}

@Test func sidebarUsesSelectedRulerAndAggregatesHiddenStationIntervals() throws {
    let wrong = Ruler(name: "非排图标尺", intervals: [
        .init(from: "甲", to: "乙", runtime: 999, startAllowance: 0, stopAllowance: 0)
    ])
    let selected = Ruler(name: "排图标尺", intervals: [
        .init(from: "甲", to: "乙", runtime: 100, startAllowance: 0, stopAllowance: 0),
        .init(from: "乙", to: "丙", runtime: 150, startAllowance: 0, stopAllowance: 0),
        .init(from: "丙", to: "丁", runtime: 200, startAllowance: 0, stopAllowance: 0)
    ], different: false)
    let railway = Railway(name: "测试线", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10),
        .init(name: "丙", kilometer: 20, visible: false), .init(name: "丁", kilometer: 30)
    ], rulers: [wrong, selected], ordinateRulerName: "排图标尺")
    let through = Train(number: "G1", category: "客车", passenger: 1, origin: "乙", destination: "丁", color: .blue,
                        stops: [.init(station: "乙", arrival: 480, departure: 480), .init(station: "丁", arrival: 500, departure: 500)])
    let extra = Train(number: "G2", category: "客车", passenger: 1, origin: "丙", destination: "丁", color: .red,
                      stops: [.init(station: "丙", arrival: 510, departure: 510), .init(station: "丁", arrival: 520, departure: 520)])
    let renderer = DiagramRenderer(railways: [railway], trains: [through, extra], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24)
    let downRows = renderer.sidebarIntervalRows(direction: 1)
    #expect(downRows.map { "\($0.from)→\($0.to)" } == ["甲→乙", "乙→丁"])
    #expect(downRows.map(\.rulerText) == ["1:40", "5:50"])
    #expect(downRows.map(\.passenger) == [0, 2])
    #expect(renderer.sidebarIntervalRows(direction: -1).map(\.rulerText) == ["5:50", "1:40"])
    let document = DiagramDocument(title: "测试", railways: [railway], pages: [], trains: [through, extra])
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(document, pretty: false), fallbackName: "回退")
    #expect(restored.railways[0].rulers[1].different == false)

    var differentRailway = railway
    differentRailway.rulers[1].different = true
    let differentRenderer = DiagramRenderer(railways: [differentRailway], trains: [], paths: [], selectedTrainID: nil,
                                            scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                            secondsPerPixel: 25, periodHours: 24)
    #expect(differentRenderer.sidebarIntervalRows(direction: -1).map(\.rulerText) == ["NA", "NA"])
}

@Test func separatesQtUpDownIntervalCountColumns() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let down = Train(number: "G1", category: "客车", passenger: 1, origin: "甲", destination: "乙", color: .blue,
                     stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 490, departure: 490)])
    let up = Train(number: "X2", category: "货车", passenger: 0, origin: "乙", destination: "甲", color: .red,
                   stops: [.init(station: "乙", arrival: 500, departure: 500), .init(station: "甲", arrival: 510, departure: 510)])
    var margins = DiagramMargins()
    margins.leftWhite = 20; margins.rightWhite = 15
    margins.rulerLabelWidth = 80; margins.countLabelWidth = 100
    let renderer = DiagramRenderer(railways: [railway], trains: [down, up], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, margins: margins, periodHours: 24)
    let downRow = try #require(renderer.intervalBarRows().first)
    let upRow = try #require(renderer.intervalBarRows(direction: -1).first)
    #expect((downRow.from, downRow.to, downRow.passenger, downRow.freight) == ("甲", "乙", 1, 0))
    #expect((upRow.from, upRow.to, upRow.passenger, upRow.freight) == ("乙", "甲", 0, 1))
    let sectionCounts = DiagramAnalysis.intervalCounts(on: railway, trains: [down, up])
    #expect(sectionCounts.map(\.direction) == ["下行", "上行"])
    #expect(sectionCounts.map(\.total) == [1, 1])
    #expect(CSVExchange.intervalCountCSV(for: railway, trains: [down, up]).contains("上行,乙,甲,1"))
    #expect(renderer.sidebarColumnCenter(direction: 1, countBar: false) == 40)
    #expect(renderer.sidebarColumnCenter(direction: -1, countBar: false) == 80)
    #expect(renderer.sidebarColumnCenter(direction: -1, countBar: true)
            - renderer.sidebarColumnCenter(direction: 1, countBar: true) == 50)
    #expect(renderer.mileBarCenter == 117.5)
    #expect(renderer.leftStationNameCenter == 165)
    #expect(renderer.rightStationNameCenter == renderer.chartWidth - 145)
}

@Test func sectionCountsFollowOneWayStationIntervalChains() throws {
    let railway = Railway(name: "测试线", stations: [
        .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10, direction: 2),
        .init(name: "丙", kilometer: 20)
    ])
    let down = Train(number: "G1", category: "客车", origin: "甲", destination: "丙", color: .blue,
                     stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "丙", arrival: 500, departure: 500)])
    let up = Train(number: "G2", category: "客车", origin: "丙", destination: "甲", color: .red,
                   stops: [.init(station: "丙", arrival: 510, departure: 510), .init(station: "甲", arrival: 530, departure: 530)])
    let counts = DiagramAnalysis.intervalCounts(on: railway, trains: [down, up])
    #expect(counts.map { "\($0.from)→\($0.to)" } == ["甲→丙", "丙→乙", "乙→甲"])
    #expect(counts.map(\.total) == [1, 1, 1])
    let renderer = DiagramRenderer(railways: [railway], trains: [down, up], paths: [], selectedTrainID: nil,
                                   scale: 1, startHour: 8, endHour: 9, maxPassedStations: 3,
                                   secondsPerPixel: 25, periodHours: 24)
    #expect(renderer.intervalBarRows().map { "\($0.from)→\($0.to)" } == ["甲→丙"])
    #expect(renderer.intervalBarRows(direction: -1).map { "\($0.from)→\($0.to)" } == ["丙→乙", "乙→甲"])
}

@Test @MainActor func copiesSideBarVisibilityWithPageDisplaySettingsAndUndo() {
    var source = DiagramPage(name: "源", railwayNames: [])
    source.showRulerBar = false; source.showMileBar = false; source.showCountBar = false
    let workspace = DiagramWorkspace(document: DiagramDocument(title: "测试", railways: [], pages: [source, .init(name: "目标", railwayNames: [])], trains: []))
    #expect(workspace.applyActivePageDisplaySettingsToAllPages() == 1)
    #expect(!workspace.document.pages[1].showRulerBar && !workspace.document.pages[1].showMileBar && !workspace.document.pages[1].showCountBar)
    workspace.undo()
    #expect(workspace.document.pages[1].showRulerBar && workspace.document.pages[1].showMileBar && workspace.document.pages[1].showCountBar)
}

@Test @MainActor func roundTripsQtLabelAvoidanceAndSeparatesOverlappingLabels() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let first = Train(number: "G100", category: "客车", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let second = Train(number: "D200", category: "客车", origin: "甲", destination: "乙", color: .red, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 515, departure: 515)])
    var page = DiagramPage(name: "图", railwayNames: ["测试线"])
    page.avoidLabelOverlap = true; page.startLabelHeight = 27; page.endLabelHeight = 19; page.baseLabelHeight = 10; page.stepLabelHeight = 12; page.trainLabelColor = 1
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(.init(title: "测试", railways: [railway], pages: [page], trains: [first, second]), pretty: false), fallbackName: "回退")
    #expect(restored.pages[0].avoidLabelOverlap && restored.pages[0].startLabelHeight == 27 && restored.pages[0].endLabelHeight == 19 && restored.pages[0].baseLabelHeight == 10 && restored.pages[0].stepLabelHeight == 12 && restored.pages[0].trainLabelColor == 1)

    let renderer = DiagramRenderer(railways: [railway], trains: [first, second], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, avoidLabelOverlap: true, baseLabelHeight: 10, stepLabelHeight: 12)
    #expect(renderer.labelOffsets()[first.id] == 10)
    #expect(renderer.labelOffsets()[second.id] == 22)

    let fixedHeightRenderer = DiagramRenderer(railways: [railway], trains: [first], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, avoidLabelOverlap: false, startLabelHeight: 27, endLabelHeight: 19, trainLabelColor: 1)
    #expect(fixedHeightRenderer.labelOffsets()[first.id] == 27)
    #expect(fixedHeightRenderer.endLabelHeight == 19)
    #expect(fixedHeightRenderer.trainLabelColor == 1)
}

@Test func roundTripsAndAppliesQtStartEndLabelVisibilityRules() throws {
    let railway = Railway(name: "测试线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let terminal = Train(number: "G100", category: "客车", origin: "甲", destination: "乙", color: .blue, stops: [.init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 510, departure: 510)])
    let through = Train(number: "D200", category: "客车", origin: "外站", destination: "终站", color: .red, stops: [.init(station: "甲", arrival: 500, departure: 500), .init(station: "乙", arrival: 530, departure: 530)])
    var page = DiagramPage(name: "图", railwayNames: ["测试线"])
    page.showEndTrainName = false
    page.hideStartLabelStarting = true
    page.hideStartLabelNonStarting = true
    page.hideEndLabelTerminal = true
    page.hideEndLabelNonTerminal = true
    page.hideEndLabelLink = true
    let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(.init(title: "测试", railways: [railway], pages: [page], trains: [terminal, through]), pretty: false), fallbackName: "回退")
    let restoredPage = try #require(restored.pages.first)
    #expect(!restoredPage.showEndTrainName)
    #expect(restoredPage.hideStartLabelStarting && restoredPage.hideStartLabelNonStarting)
    #expect(restoredPage.hideEndLabelTerminal && restoredPage.hideEndLabelNonTerminal && restoredPage.hideEndLabelLink)

    let hideTerminal = DiagramRenderer(railways: [railway], trains: [terminal, through], paths: [], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, hideStartLabelStarting: true, hideStartLabelNonStarting: true, hideEndLabelTerminal: true, hideEndLabelNonTerminal: true)
    #expect(!hideTerminal.showsStartLabel(for: terminal))
    #expect(!hideTerminal.showsStartLabel(for: through))
    #expect(!hideTerminal.showsEndLabel(for: terminal))
    #expect(!hideTerminal.showsEndLabel(for: through))

    let linked = DiagramRenderer(railways: [railway], trains: [terminal, through], paths: [], routings: [.init(name: "交路", model: "", owner: "", note: "", entries: [.init(trainNumber: "G100", link: true, virtual: false), .init(trainNumber: "D200", link: true, virtual: false)])], selectedTrainID: nil, scale: 1, startHour: 8, endHour: 10, maxPassedStations: 3, secondsPerPixel: 25, periodHours: 24, hideEndLabelLink: true)
    // This peer's declared origin is 外站, not its first timetable station 甲;
    // Qt postLinkedOnRailway requires hasStartingTime and cannot link it.
    #expect(linked.routingLinks().isEmpty)
    #expect(linked.showsEndLabel(for: terminal))
    #expect(linked.showsEndLabel(for: through))
}

@Test @MainActor func explicitBatchTargetsNeverFallBackToAllTrains() {
    let workspace = DiagramWorkspace(document: .preview)
    let original = workspace.document.trains
    let first = original[0]
    let revision = workspace.session.revision
    #expect(workspace.filteredTrains.count == 2)
    #expect(workspace.duplicateFilteredTrains(targets: []) == 0)
    workspace.shiftFilteredTrains(by: 5, targets: [])
    #expect(workspace.session.revision == revision)

    #expect(workspace.duplicateFilteredTrains(offset: 5, targets: [first.id]) == 1)
    #expect(workspace.document.trains.map(\.number) == original.map(\.number) + [first.number + "-副本"])
    workspace.undo()
    #expect(workspace.document.trains.map(\.id) == original.map(\.id))

    workspace.shiftFilteredTrains(by: 5, targets: [first.id])
    #expect(workspace.document.trains[0].stops.first?.departure == first.stops[0].departure + 5)
    #expect(workspace.document.trains[1].stops == original[1].stops)
    workspace.undo()
    #expect(workspace.document.trains.map(\.stops) == original.map(\.stops))
}

@Test @MainActor func multiTrainSelectionCopiesAndRenamesOnlyTheNewTrains() {
    let workspace = DiagramWorkspace(document: .preview)
    let originals = workspace.document.trains
    let ids = Set(originals.map(\.id))
    let revision = workspace.session.revision
    workspace.selectedTrainIDs = ids
    #expect(workspace.selectedTrainIDs == ids)
    #expect(workspace.session.revision == revision)
    #expect(workspace.duplicateFilteredTrains(offset: 5, targets: ids, selectCopies: true) == 2)
    let copies = Array(workspace.document.trains.suffix(2))
    #expect(workspace.selectedTrainIDs == Set(copies.map(\.id)))
    workspace.updateTrainPresentation(id: copies[0].id, number: "新车次A")
    #expect(workspace.document.trains.map(\.number) == originals.map(\.number) + ["新车次A", copies[1].number])
    workspace.undo()
    workspace.undo()
    #expect(workspace.document.trains.map(\.id) == originals.map(\.id))
    #expect(workspace.selectedTrainIDs.isEmpty)
}
