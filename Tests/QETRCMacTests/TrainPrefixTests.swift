import Foundation
import Testing
@testable import QETRCMac

@Test @MainActor func trainPrefixChangesTypeAndPropertyTogether() throws {
    let ws = DiagramWorkspace(document: .preview)
    let original = ws.document.trains[0]
    let other = ws.document.trains[1]
    ws.updateTrainPresentation(id: original.id, category: "B")
    let updated = ws.document.trains[0]
    #expect(updated.category == "B")
    #expect(updated.passengerMode == .freight)
    #expect(updated.allNumbers == original.allNumbers)
    #expect(updated.stops == original.stops)
    #expect(ws.document.trains[1].category == other.category)
    #expect(DiagramCounterProjection.passengers(in: ws.document)[original.id] == false)
    var filter = SavedTrainFilter(name: "货运")
    filter.passengerType = 0
    #expect(filter.matches(updated, in: ws.document))
    let revision = ws.session.revision
    ws.updateTrainPresentation(id: original.id, category: "B")
    #expect(ws.session.revision == revision)
    ws.undo()
    #expect(ws.document.trains[0].category == original.category)
    #expect(ws.document.trains[0].passenger == original.passenger)
    ws.redo()
    #expect(ws.document.trains[0].passengerMode == .freight)
    ws.updateTrainPresentation(id: original.id, category: "V")
    #expect(ws.document.trains[0].passengerMode == .passenger)
}

@Test @MainActor func trainPrefixBlankAndBatchStayScoped() throws {
    let ws = DiagramWorkspace(document: .preview)
    let original = ws.document.trains[0]
    #expect(ws.createBlankTrain(number: "自定义01", category: "B", origin: "", destination: ""))
    let added = try #require(ws.selectedTrain)
    #expect(added.passengerMode == .freight)
    ws.setCategoryForFilteredTrains("N", targets: [added.id, original.id])
    #expect(ws.document.trains[1].category == DiagramDocument.preview.trains[1].category)
    #expect(ws.document.trains.filter { $0.category == "N" && $0.passengerMode == .passenger }.count == 2)
    ws.undo()
    #expect(ws.document.trains.last?.passengerMode == .freight)
    #expect(ws.document.trains[0].category == original.category)
}

@Test func trainPrefixLetterInputAndSuggestions() {
    #expect(TrainPrefix.letters(" b ") == "B")
    #expect(TrainPrefix.letters("cr") == "CR")
    for invalid in ["", " ", "123", "M1", "A B", "B-", "甲", "ß"] {
        #expect(TrainPrefix.letters(invalid) == nil)
    }
    #expect(TrainPrefix.suggestion(for: "dh23/4") == .DH)
    #expect(TrainPrefix.suggestion(for: "b123") == .B)
    #expect(TrainPrefix.suggestion(for: "V6001") == .V)
    for number in ["44201", "K", "试验01", "DJ1", "CR123", "X123"] {
        #expect(TrainPrefix.suggestion(for: number) == nil)
    }
}

@Test @MainActor func trainPrefixPresetsAndCustomRoundTrip() throws {
    let ws = DiagramWorkspace(document: .preview)
    let original = ws.document.trains[0]
    let id = original.id
    for code in ["G", "T", "K", "D", "C", "S", "Z", "N", "V", "Y", "B", "DH", "X"] {
        let expected: TrainPassenger = ["B","DH"].contains(code) ? .freight : .passenger
        ws.updateTrainPresentation(id: id, category: code)
        let data = try QETRCFileEncoder.encode(ws.document)
        let document = try QETRCFileDecoder.decode(data, fallbackName: "字头")
        let train = document.trains[0]
        #expect(train.allNumbers == original.allNumbers)
        #expect(train.category == code)
        #expect(train.passengerMode == expected)
        #expect(DiagramCounterProjection.passengers(in: document)[train.id] == (expected == .passenger))
    }
    ws.updateTrainPresentation(id: id, category: "CR")
    ws.updateTrainPresentation(id: id, passenger: TrainPassenger.freight.rawValue)
    let data = try QETRCFileEncoder.encode(ws.document)
    let reopened = try QETRCFileDecoder.decode(data, fallbackName: "自定义")
    #expect(reopened.trains[0].category == "CR")
    #expect(reopened.trains[0].passengerMode == .freight)
    #expect(reopened.trains[0].prefixPassenger == nil)
}

@Test @MainActor func trainPrefixLegacyTypesAndUnknownAttributesAreNotRewritten() throws {
    let input = #"{"line":{"name":"旧图","stations":[]},"trains":[{"checi":["K145","",""],"type":"快速","passenger":1,"timetable":[]},{"checi":["T3","",""],"type":"特快","passenger":2,"timetable":[]},{"checi":["B9","",""],"type":"自定义","passenger":9,"timetable":[]}]}"#
    let doc = try QETRCFileDecoder.decode(Data(input.utf8), fallbackName: "旧图")
    let ws = DiagramWorkspace(document: doc)
    ws.updateTrainPresentation(id: doc.trains[0].id, visible: false)
    let roundTrip = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(ws.document), fallbackName: "旧图")
    #expect(roundTrip.trains.map(\.legacyTypeLabel) == ["K · 快速", "T · 特快", "自定义"])
    #expect(roundTrip.trains.map(\.category) == ["快速", "特快", "自定义"])
    #expect(roundTrip.trains.map(\.passenger) == [1, 2, 9])
    #expect(roundTrip.trains.allSatisfy { $0.prefixPassenger == nil })
}

@Test @MainActor func trainPrefixInferenceOnlyFillsUnmatchedNewNumbers() {
    var doc = DiagramDocument.preview
    doc.trains[0].number = "B10"
    doc.trains[1].number = "N10"
    doc.typeRules = [TrainTypeRule(category: "本图试验车", pattern: "^N10$", passenger: true)]
    let ws = DiagramWorkspace(document: doc)
    ws.inferAllTrainTypes()
    #expect(ws.document.trains.map(\.category) == ["B", "本图试验车"])
    #expect(ws.document.trains.map(\.passenger) == [0, 1])
    ws.undo()
    #expect(ws.document.trains.map(\.category) == doc.trains.map(\.category))
}
