import Foundation
import Testing
@testable import QETRCMac

struct FittedPaintRulerTests {
    let railway=Railway(name:"测试",stations:["甲","乙","丙"].enumerated().map{Station(name:$0.element,kilometer:Double($0.offset))})
    @Test func usesDirectedFittedTimingsAndExplicitAllowances() throws {
        let fit=SidebarRuler(id:UUID(),title:"拟合",name:"K",seconds:[.init(from:0,to:1):100,.init(from:1,to:2):120,.init(from:2,to:1):140,.init(from:1,to:0):160])
        let candidate=PaintRulerOption(fitted:fit,allowances:[true:.init(start:10,stop:20),false:.init(start:30,stop:40)])
        let ruler=try #require(candidate.materialize(on:railway))
        #expect(ruler.different)
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        let down=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丙",departure:start,dwell:[:],periodHours:24)
        #expect(down.last?.arrivalTime.seconds==25450)
        let up=try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"丙",destination:"甲",departure:start,dwell:[:],periodHours:24)
        #expect(up.last?.arrivalTime.seconds==25570)
        #expect(candidate.id==fit.id)
    }
    @Test func rejectsMissingLegAndUnknownAllowanceRatherThanInventing() throws {
        let fit=SidebarRuler(id:UUID(),title:"拟合",name:"单向",seconds:[.init(from:0,to:1):100])
        let candidate=PaintRulerOption(fitted:fit,allowances:[true:.init(start:nil,stop:20)])
        #expect(candidate.materialize(on:railway)==nil)
        #expect(candidate.materialize(on:railway,direction:false,start:10,stop:20)==nil)
        #expect(candidate.missing(on:railway,path:[0,1,2])==["乙 → 丙"])
        let ruler=try #require(candidate.materialize(on:railway,direction:true,start:10,stop:20))
        #expect(ruler.intervals.count==1)
        let start=try #require(TrainTimeValue(hours:7,minutes:0))
        #expect(throws:RulerDirectScheduler.Failure.self) { try RulerDirectScheduler.generate(railway:railway,ruler:ruler,origin:"甲",destination:"丙",departure:start,dwell:[:],periodHours:24) }
    }
    @MainActor @Test func fittedOptionSurvivesOnlyHeadwayRuleChangeAndCanBePersisted() throws {
        let workspace=DiagramWorkspace(document:DiagramDocument(title:"测试",railways:[railway],pages:[],trains:[]))
        let rail=workspace.activeRailway
        let fit=SidebarRuler(id:UUID(),title:"拟合",name:"K",seconds:[.init(from:0,to:1):100,.init(from:1,to:2):120])
        let initial=workspace.session.revision
        workspace.windowState.rulerCatalogStudies[rail.id]=SpeedRulerStudy(documentID:workspace.session.documentID,revision:initial,railwayID:rail.id,rulers:[fit],paintAllowances:[fit.id:[true:.init(start:10,stop:20)]])
        #expect(workspace.paintRulerOptions(on:rail).map(\.id)==[fit.id])
        #expect(workspace.synchronizePaintHeadwayRules(railwayID:rail.id,rules:.init(trackingSeconds:120,stationClearanceSeconds:120)))
        #expect(workspace.session.revision != initial)
        #expect(workspace.paintRulerOptions(on:workspace.activeRailway).map(\.id)==[fit.id])
        #expect(workspace.persistFittedPaintRulers(on:workspace.activeRailway))
        #expect(workspace.activeRailway.rulers.count==1)
        #expect(workspace.activeRailway.rulers[0].intervals.map(\.runtime)==[100,120])
        #expect(workspace.paintRulerOptions(on:workspace.activeRailway).count==1)
        #expect(workspace.paintRulerOptions(on:workspace.activeRailway).first?.stored != nil)
        #expect(workspace.isDirty)
    }
}
