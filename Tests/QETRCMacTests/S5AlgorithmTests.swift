import Foundation
import Testing
@testable import QETRCMac

// Expectations trace to frozen trainline.cpp:452 and timetablecorrector.cpp.
private func s5Train(_ rows: [(String, Int, Int)]) -> Train {
    Train(number: "S5", category: "", origin: "", destination: "", color: .blue,
          stops: rows.map { .init(station: $0.0, arrival: $0.1, departure: $0.2) })
}
private var s5Rail: Railway { Railway(name: "S5线", stations: [
    .init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10), .init(name: "丙", kilometer: 20)]) }

@Test func s5InterpolationNormalizesAcrossMidnight() {
    var train = s5Train([("甲", 1430, 1430), ("丙", 10, 10)])
    #expect(TimetableInterpolation.interpolate(train: &train, on: s5Rail) == 1)
    #expect(train.stops[1].arrivalTime.seconds == 0)
    #expect(train.origin.isEmpty && train.destination.isEmpty)
}

@Test func s5InterpolationEqualTimesMeansOneFullPeriod() {
    var train = s5Train([("甲", 480, 480), ("丙", 480, 480)])
    #expect(TimetableInterpolation.interpolate(train: &train, on: s5Rail) == 1)
    #expect(train.stops[1].arrivalTime.seconds == Int64(72_000))
}

@Test func s5InterpolationMergesUnboundRowsWithoutLosingMetadata() {
    var train = s5Train([("甲", 480, 480), ("外站", 484, 484), ("丙", 500, 500)])
    train.stops[1].track = "9"; train.stops[1].note = "原始记录"
    let before = train.stops[1]
    #expect(TimetableInterpolation.interpolate(train: &train, on: s5Rail) == 1)
    #expect(train.stops.map(\.station) == ["甲", "外站", "乙", "丙"])
    #expect(train.stops[1] == before)
}

@Test func s5CorrectionDoesNotRewriteClocksOrUndeclaredEndpoints() {
    var train = s5Train([("甲", 1430, 1435), ("乙", 10, 5)])
    let before = train
    #expect(TrainOperations.correctTimetable(&train) == 0)
    #expect(train.stops == before.stops)
    #expect(train.origin.isEmpty && train.destination.isEmpty)
}

@Test func s5CorrectionReordersRowsPreservingTheirWholePayload() {
    var train = s5Train([("甲", 600, 600), ("丙", 620, 620), ("乙", 610, 610), ("丁", 630, 630)])
    train.stops[1].note = "丙备注"; train.stops[2].track = "2"
    let original = train.stops
    #expect(TrainOperations.correctTimetable(&train) > 0)
    #expect(train.stops.map(\.station) == ["甲", "乙", "丙", "丁"])
    #expect(train.stops == [original[0], original[2], original[1], original[3]])
    #expect(train.origin.isEmpty && train.destination.isEmpty)
}

@Test func s5RulerUsesOfficialModeAndSeparatesAttachments() throws {
    let rail = Railway(name: "标尺", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    var fast = s5Train([("甲", 0, 0), ("乙", 10, 10)])
    var slow = s5Train([("甲", 0, 0), ("乙", 14, 14)])
    fast.number = "快"; slow.number = "慢"
    let result = try RulerSynthesis.synthesize(name: "众数", railway: rail, trains: [fast, slow])
    // Equally frequent observations select the smaller mode in frozen Qt.
    #expect(result.intervals[0].runtime == 600)
    #expect(result.intervals[0].startAllowance == 120)
    #expect(result.intervals[0].stopAllowance == 120)
}

@Test func s5PlannerUsesOfficialGapRatherThanMinuteScanning() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let ruler = Ruler(name: "标", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    let fixed = Train(number: "固定", category: "", origin: "甲", destination: "乙", color: .blue, stops: [
        .init(station: "甲", arrival: 480, departure: 480), .init(station: "乙", arrival: 490, departure: 490)])
    let target = Train(number: "待排", category: "", origin: "甲", destination: "乙", color: .blue, stops: [
        .init(station: "甲", arrival: 480, departure: 480, arrivalSecond: 17, departureSecond: 17)])
    var doc = DiagramDocument(title: "", railways: [rail], pages: [], trains: [fixed, target])
    #expect(GreedyPlanner.plan(trainID: target.id, ruler: ruler, in: &doc, earliestDeparture: 480) != nil)
    #expect(doc.trains[1].stops[0].departureTime.seconds == Int64(29_160))
    #expect(doc.trains[0].stops == fixed.stops)
    #expect(doc.trains[1].id == target.id)
}

@Test func s5GreedyOverflowInputFailsWithoutArithmeticTrap() {
    let ruler = Ruler(name: "溢出", intervals: [.init(from: "甲", to: "乙", runtime: Int.max, startAllowance: 1, stopAllowance: 0)])
    let doc = DiagramDocument(title: "", railways: [s5Rail], pages: [], trains: [])
    let request = GreedyPaintEngine.Request(railway: s5Rail, ruler: ruler, direction: 0, start: 0, end: 2, anchor: 0,
                                          anchorTime: TrainTimeValue(secondsSinceStart: 0)!)
    #expect(GreedyPaintEngine(document: doc, request: request) == nil)
}

@Test func s5GreedyPreservesWholeOriginalRowsAndUndeclaredEndpoints() {
    let railway = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let ruler = Ruler(name: "标", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    var train = s5Train([("甲::客场", 480, 480), ("乙", 490, 490)])
    train.stops[0].business = true; train.stops[0].track = "股道"; train.stops[0].note = "原始附注"
    let original = train.stops
    var doc = DiagramDocument(title: "", railways: [railway], pages: [], trains: [train])
    #expect(GreedyPlanner.plan(trainID: train.id, ruler: ruler, in: &doc, earliestDeparture: 480) != nil)
    #expect(doc.trains[0].stops == original)
    #expect(doc.trains[0].origin.isEmpty && doc.trains[0].destination.isEmpty)
}

@Test func s5GreedyAxisRetainsCalculatedPassAtEqualOrdinate() {
    var rail = s5Rail
    rail.ordinateRulerName = "纵"
    rail.rulers = [.init(name: "纵", intervals: [
        .init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0),
        .init(from: "乙", to: "丙", runtime: 0, startAllowance: 120, stopAllowance: 0)])]
    let doc = DiagramDocument(title: "", railways: [rail], pages: [], trains: [s5Train([("甲", 480, 480), ("丙", 500, 500)])])
    let axis = GreedyEventAxis.build(document: doc, railway: rail, excluding: nil, defaultGap: 360, constraints: [:])
    #expect(axis?.events[1]?.count == 1)
    #expect(axis?.events[1]?.first?.time == Int64(30_000))
    #expect(axis?.events[1]?.first?.append == false)
}

@Test func s5RulerUndefinedModeTieAndInvalidOptionsAreExplicit() {
    let rail = Railway(name: "线", stations: [.init(name: "甲", kilometer: 0), .init(name: "乙", kilometer: 10)])
    let trains = (0..<4).map { mask -> Train in
        var t = s5Train([("甲", 0, 0), ("乙", 10 + mask, 10 + mask)])
        t.number = "样本\(mask)"; t.origin = mask & 1 != 0 ? "甲" : ""; t.destination = mask & 2 != 0 ? "乙" : ""
        return t
    }
    #expect(throws: RulerSynthesis.SynthesisError.self) { _ = try RulerSynthesis.synthesize(name: "", railway: rail, trains: trains) }
    #expect(throws: RulerSynthesis.SynthesisError.self) { _ = try RulerSynthesis.synthesize(name: "", railway: rail, trains: trains, options: .init(precision: 0)) }
    #expect(throws: RulerSynthesis.SynthesisError.self) { _ = try RulerSynthesis.synthesize(name: "", railway: rail, trains: trains, periodHours: Int.max) }
}

@Test @MainActor func s5InterpolationTransactionUndoRedoAndNoOpPreserveHistory() {
    let train = s5Train([("甲", 1430, 1430), ("丙", 10, 10)])
    let workspace = DiagramWorkspace(document: .init(title: "", railways: [s5Rail], pages: [], trains: [train]))
    workspace.selectedTrainID = train.id
    let before = workspace.session.revision
    workspace.interpolateSelectedTrain()
    let edited = workspace.document.trains[0].stops
    #expect(workspace.session.revision != before && edited.count == 3)
    #expect(edited[1].arrivalTime.seconds == 0)
    workspace.undo()
    #expect(workspace.document.trains[0].stops == train.stops && workspace.session.canRedo)
    let restored = workspace.session.revision
    workspace.correctAllTimetables()
    #expect(workspace.session.revision == restored && workspace.session.canRedo)
    workspace.redo()
    #expect(workspace.document.trains[0].stops == edited)
    let redone = workspace.session.revision
    workspace.interpolateSelectedTrain()
    #expect(workspace.session.revision == redone)
    #expect(workspace.document.trains[0].origin.isEmpty && workspace.document.trains[0].destination.isEmpty)
}

@Test @MainActor func s5PartialGreedyCandidateDoesNotDestroyRowsOrHistory() {
    let rail = s5Rail
    let train = s5Train([("甲", 480, 480), ("乙", 490, 490), ("丙", 500, 500)])
    let workspace = DiagramWorkspace(document: .init(title: "", railways: [rail], pages: [], trains: [train]))
    workspace.selectedTrainID = train.id
    let revision = workspace.session.revision, saved = workspace.session.savedStateID
    let ruler = Ruler(name: "不全", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    workspace.greedyPlanSelectedTrain(using: ruler)
    #expect(workspace.session.revision == revision && workspace.session.savedStateID == saved)
    #expect(workspace.document.trains[0].stops == train.stops)
    #expect(!workspace.session.canUndo)
}

@Test func s5GreedyDoesNotFallbackFromInvalidExplicitPath() {
    let rail = s5Rail
    let train = s5Train([("甲", 480, 480)])
    let path = TrainPath(name: "坏引用", note: "保留", startStation: "甲", segments: [
        .init(railwayName: "不存在", endStation: "乙")], trainNumbers: [train.number], valid: true)
    var doc = DiagramDocument(title: "", railways: [rail], pages: [], trains: [train], paths: [path])
    doc.resolvePathReferences()
    let ruler = Ruler(name: "标", intervals: [.init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    #expect(GreedyPlanner.plan(trainID: train.id, ruler: ruler, in: &doc, earliestDeparture: 480, railwayID: rail.id) == nil)
    #expect(doc.trains[0].stops == train.stops)
    #expect(doc.paths[0].trainNumbers == [train.number] && doc.paths[0].note == "保留")
}

@Test func s5CrossCycleForbidUnsafeOfficialCandidateCannotOverwriteOriginal() {
    var rail = s5Rail
    rail.forbids = [.init(name: "综合维修", from: "甲", to: "乙", start: 1420, end: 20)]
    let train = s5Train([("甲", 1425, 1425), ("乙", 1435, 1435), ("丙", 5, 5)])
    let ruler = Ruler(name: "标", intervals: [
        .init(from: "甲", to: "乙", runtime: 600, startAllowance: 0, stopAllowance: 0),
        .init(from: "乙", to: "丙", runtime: 600, startAllowance: 0, stopAllowance: 0)])
    var doc = DiagramDocument(title: "", railways: [rail], pages: [], trains: [train])
    #expect(GreedyPlanner.plan(trainID: train.id, ruler: ruler, in: &doc, earliestDeparture: 1425) == nil)
    #expect(doc.trains[0].stops == train.stops)
    #expect(doc.trains[0].origin.isEmpty && doc.trains[0].destination.isEmpty)
}
