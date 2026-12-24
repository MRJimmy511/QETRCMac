import Foundation
import Testing
@testable import QETRCMac

@Suite @MainActor struct Prefix2026Tests {
    @Test(arguments:["X","G","T","K","D","C","S","Z","N","V","Y","B","DH","DJ","无字头","CR"])
    func createSwitchAndReopen(_ code: String) throws {
        let number = code == "无字头" ? "45123" : code+"82"
        let passenger = !["B","DH","DJ","无字头","CR"].contains(code)
        let suggested = TrainPrefix.newTrainType(for:number)
        #expect(suggested?.rawValue == (code == "CR" ? nil : code))
        let w = DiagramWorkspace(document:.preview)
        let custom = try #require(TrainPrefix.letters("cr"))
        #expect(w.createBlankTrain(number:number, category:suggested?.rawValue ?? custom, origin:"",destination:""))
        let id = try #require(w.selectedTrain?.id)
        if code == "CR" { w.updateTrainPresentation(id:id, passenger:0) }
        func verify(_ doc: DiagramDocument) throws {
            let item = try #require(doc.trains.first { $0.number == number })
            #expect(item.category == code)
            #expect(item.passenger == (passenger ? 2 : 0))
            #expect(DiagramCounterProjection.passengers(in:doc)[item.id] == passenger)
            var f = SavedTrainFilter(name:"客货")
            f.passengerType = 2
            #expect(f.matches(item,in:doc) == passenger)
            f.passengerType = 0
            #expect(f.matches(item,in:doc) != passenger)
        }
        try verify(w.document)
        w.updateTrainPresentation(id:id,category:passenger ? "DH" : "D")
        #expect(w.document.trains.last?.passenger == (passenger ? 0 : 2))
        #expect(w.document.trains.last?.number == number)
        w.undo()
        try verify(w.document)
        w.redo()
        #expect(w.document.trains.last?.category == (passenger ? "DH" : "D"))
        w.undo()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir, withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:dir) }
        let url = dir.appendingPathComponent("prefix.pyetgr")
        w.sourceURL = url
        w.save()
        try verify(QETRCFileDecoder.decode(Data(contentsOf:url),fallbackName:"重开"))
    }

    @Test func historicalFlags() throws {
        let values = [("X1","X",0),("X2","行包",0),("T5","特快",2),("K6","快速",2),("5619","普客",2),("X3","X",1)]
        let trains = values.map { number,type,flag in
            Train(number:number,category:type,passenger:flag,origin:"",destination:"",color:.blue,stops:[])
        }
        let d = DiagramDocument(title:"旧图",railways:[],pages:[],trains:trains)
        let after = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(d),fallbackName:"旧图")
        #expect(after.trains.map(\.number) == trains.map(\.number))
        #expect(after.trains.map(\.category) == trains.map(\.category))
        #expect(after.trains.map(\.passenger) == trains.map(\.passenger))
        let actual = DiagramCounterProjection.passengers(in:after)
        #expect(actual[after.trains[0].id] == false)
        #expect(after.trains.last?.prefixPassenger == nil)
        #expect(TrainPrefix.newTrainType(for:"dj1001") == .DJ)
        #expect(TrainPrefix.newTrainType(for:"dh32/1") == .DH)
        #expect(TrainPrefix.newTrainType(for:"0T8865") == nil)
        #expect(TrainPrefix.newTrainType(for:"DJA99") == nil)
    }
}

extension Prefix2026Tests {
    @Test func combinedCodesBeforeGenericD() {
        var trains = DiagramDocument.preview.trains
        trains[0].number = "DH81"
        trains[1].number = "DJ82"
        let rule = TrainTypeRule(category:"动车",pattern:"^D",passenger:true)
        TrainOperations.inferCategories(trains:&trains,rules:[rule])
        #expect(trains.map(\.category) == ["DH","DJ"])
        #expect(trains.map(\.passenger) == [0,0])
        let custom = TrainTypeRule(category:"试验",pattern:"^DJ82$",passenger:false)
        TrainOperations.inferCategories(trains:&trains,rules:[custom,rule])
        #expect(trains[1].category == "试验")
    }
}
