import Foundation
import Testing
@testable import QETRCMac

@Suite struct SpeedRulerTests {
    typealias Fit = SpeedRulerFit
    func sample(_ n: Int, _ a: Bool = false, _ b: Bool = false) -> Fit.Observation {
        .init(number:"同名",seconds:n,start:a,stop:b)
    }
    func uniform(_ n: Int, count: Int = 10) -> Fit.Series {
        Dictionary(uniqueKeysWithValues:(0..<count).map { ($0,sample(n)) })
    }
    @Test func fixedEffectsAndRequiredStop() throws {
        var trains = [Fit.Series]()
        for i in 0..<6 {
            var data = uniform(240)
            let start = 40+i*10, stop = 90-i*10
            data[i] = sample(240+stop,false,true)
            data[i+1] = sample(240+start,true,false)
            data[8] = sample(360+stop,false,true)
            data[9] = sample(300+start,true,false)
            trains.append(data)
        }
        let fits = Fit.estimate(trains,tolerance:15,cutoff:50,grid:.ten)
        let r = try #require(fits.first)
        #expect(fits.count == 1)
        #expect(r.inferred == [8,9] && r.profile[8] == 360 && r.profile[9] == 300)
        #expect(r.allowances[1] == Fit.Allowance(start:50,stop:80))
        #expect(r.allowances[4] == Fit.Allowance(start:80,stop:50))
        #expect(r.errors.values.flatMap { $0 }.allSatisfy { $0 == 0 })
        let dependent = [0:sample(430,true,true),1:sample(510,true,true)]
        #expect(Fit.fitAllowance(dependent,controls:[0:300,1:380],grid:.ten,cutoff:60) == nil)
        #expect(Fit.fitAllowance(dependent,controls:[:],grid:.ten,cutoff:60) == nil)
    }

    @Test func turnbackSharesOnePair() throws {
        var out = uniform(240), back = uniform(310)
        out[0] = sample(280,true,false)
        back[0] = sample(400,false,true)
        let r = Fit.estimateDirections([[out,uniform(240),uniform(240)],[back,uniform(310),uniform(310)]],
                                       tolerance:15,cutoff:60,grid:.ten)
        #expect(r.count == 2 && r.allSatisfy { $0.first?.allowances[0] == .init(start:40,stop:90) })
    }

    @Test func rulerCatalogCombinesFileAndFittedWithoutOverwriting() throws {
        let stations = [Station(name:"甲",kilometer:0),Station(name:"乙",kilometer:10)]
        let stored = Ruler(name:"既有",intervals:[.init(from:"甲",to:"乙",runtime:300,startAllowance:60,stopAllowance:30)])
        let railway = Railway(name:"线路",stations:stations,rulers:[stored])
        let leg = RailwayLeg.chain(stations,down:true)[0]
        let fitted = SidebarRuler(id:UUID(),title:"拟合标尺",name:"方案",seconds:[leg:290])
        let catalog = FittedRulerOverview.catalog(railway:railway,fitted:[fitted],showAdditions:true)
        #expect(catalog.rulers.map(\.title) == ["文件","拟合"])
        #expect(catalog.rulers[0].seconds[leg] == 300 && catalog.rulers[1].seconds[leg] == 290)
        #expect(catalog.tsv.contains("文件 · 既有\t拟合 · 方案"))
        #expect(catalog.tsv.contains("甲 → 乙\t300 / 60 / 30\t290 / — / —"))
        #expect(FittedRulerOverview.catalog(railway:railway,fitted:[fitted],includeFitted:false).rulers.count == 1)
        #expect(FittedRulerOverview.catalog(railway:railway,fitted:[fitted],includeFile:false).rulers.first?.title == "拟合")
    }

    @Test func fittedRulerOverviewKeepsDirectionsAndMissingCells() throws {
        let rail = Railway(name:"单测",stations:(0...2).map { Station(name:"站\($0)",kilometer:Double($0)) })
        let down = RailwayLeg.chain(rail.stations,down:true)
        let up = RailwayLeg.chain(rail.stations,down:false)
        let fast = SidebarRuler(id:UUID(),title:"拟合标尺",name:"快",seconds:[down[0]:100,down[1]:110,up[0]:120])
        let slow = SidebarRuler(id:UUID(),title:"拟合标尺",name:"慢",seconds:[down[0]:200,up[1]:230])
        let overview=FittedRulerOverview(railway:rail,rulers:[fast,slow])
        #expect(overview.directions.count == 2)
        #expect(overview.directions[0].count(fast) == 2 && overview.directions[1].count(fast) == 1)
        #expect(overview.directions[0].sum(fast) == 210)
        #expect(overview.directions[0].tsv.contains("站1 → 站2\t110\t\n"))
        #expect(overview.directions[1].tsv.contains("站2 → 站1\t120\t\n"))
        #expect(overview.tsv.contains("上行区间（秒）"))
    }

    @Test func separateDepartureWait() throws {
        #expect(sample(100,true,false).removingDepartureWait(5)?.seconds == 95)
        #expect(sample(100,false,true).removingDepartureWait(5)?.seconds == 100)
        #expect(sample(100,false,false).removingDepartureWait(5)?.seconds == 100)
        #expect(sample(100,true,true).removingDepartureWait(0)?.seconds == 100)
        #expect(sample(4,true,true).removingDepartureWait(5) == nil)
        #expect(sample(100,true,true).removingDepartureWait(-1) == nil)
    }

    @Test func reserveReferenceLeavesOutEntireTrains() throws {
        var fast = uniform(200)
        fast[0] = sample(210,true,false)
        fast[9] = sample(210,false,true)
        let slow = Dictionary(uniqueKeysWithValues:(0..<10).map { ($0,sample(240,true,true)) })
        let rows = [fast,fast,fast] + Array(repeating:slow,count:8)
        let r = try #require(Fit.estimateDirections([rows],tolerance:5,cutoff:15,
            fixedStart:10,fixedStop:10,reserveLimit:40)[0].first)
        let a = try #require(r.reserveAudit)
        #expect(a.referenceIDs == [0,1,2])
        #expect(r.profile.values.allSatisfy { $0 == 200 })
        #expect(a.margins.count == 80 && a.margins.allSatisfy { $0 == 20 })
        #expect(a.heldOut.values.flatMap { $0.values }.count == 80)
        #expect(a.heldOutMAE == 0)
        #expect(a.rawMAE == 1600.0/110.0)
        #expect(r.members[3]?[0]?.seconds == 240)
        #expect(Fit.reserveComparison(rows,tolerance:5,cutoff:15,limit:40).count == 3)
        // No reference with sufficient pass observations: do not invent a margin.
        #expect(Fit.reserveReference([slow,slow,slow],tolerance:5,cutoff:15,start:10,stop:10,limit:40) == nil)
        // A genuine slower passing pattern is not silently treated as waiting.
        let distinct = uniform(260)
        #expect(Fit.reserveReference(rows+[distinct,distinct,distinct],tolerance:5,cutoff:15,start:10,stop:10,limit:40) == nil)
    }

    @Test func fixedBothWithoutThroughObservations() throws {
        let data = Dictionary(uniqueKeysWithValues:(0..<8).map { ($0,sample(220+$0*10,true,true)) })
        let fits = Fit.estimateDirections([[data,data,data]],tolerance:5,cutoff:15,fixedStart:10,fixedStop:20)
        let r = try #require(fits.first?.first)
        #expect(r.profile == Dictionary(uniqueKeysWithValues:(0..<8).map { ($0,190+$0*10) }))
        #expect(r.inferred.count == 8)
        #expect(r.allowances.count == 3 && r.allowances.values.allSatisfy { $0 == .init(start:10,stop:20) })
        #expect(r.errors.values.flatMap { $0 }.allSatisfy { $0 == 0 })
    }

    @Test func oneFixedOneInferred() throws {
        var a = uniform(200)
        a[0] = sample(240,true,true)
        a[1] = sample(240,true,true)
        a[8] = sample(340,true,true)
        let r = try #require(Fit.estimateDirections([[a,a,uniform(200),uniform(200)]],
            tolerance:5,cutoff:15,fixedStart:10).first?.first)
        #expect(r.allowances[0] == .init(start:10,stop:30))
        #expect(r.profile[8] == 200) // repeated true through observations take priority
        let other = Fit.estimatePair(a,controls:[0:200,1:200],policy:.init(fixedStop:15))
        #expect(other.pair == .init(start:25,stop:15))
    }

    @Test func fixedSideDoesNotInventUnknownSide() throws {
        var a = uniform(200)
        a[8] = sample(210,true,false)
        a[9] = sample(240,true,true)
        let r = try #require(Fit.estimateDirections([[a,a,a]],tolerance:5,cutoff:15,fixedStart:10).first?.first)
        #expect(r.allowances.values.allSatisfy { $0.start == 10 && $0.stop == nil })
        #expect(r.profile[8] == 200 && r.profile[9] == nil)
    }

    @Test func noInventedMandatoryTimes() throws {
        var a = uniform(250)
        a[2] = sample(360,true,true)
        let r = try #require(Fit.estimate([a,a,a],tolerance:10,cutoff:40,grid:.ten).first)
        #expect(r.allowances.isEmpty && r.profile[2] == nil)
    }

    @Test func groupingAndRobustness() {
        var delayed = uniform(240)
        delayed[5] = sample(1300)
        var changed = uniform(240)
        for j in 4...6 { changed[j] = sample(360) }
        let trains = [uniform(240),uniform(249),delayed,uniform(400),uniform(410),changed,changed]
        let r = Fit.estimate(trains,tolerance:15,cutoff:60,grid:.ten)
        #expect(r.count == 3)
        #expect(r.contains { Set($0.members.keys) == [0,1,2] && $0.sampleCounts[5] == 2 })
        #expect(r.contains { Set($0.members.keys) == [5,6] })
        #expect(Fit.match(Fit.passages(trains[0]),Fit.passages(trains[1]),tolerance:5) == nil)
    }

    @Test func serviceSharesAndSegments() {
        let numbers = (1...3).map { "K\($0)" } + (1...10).map { "T\($0)" }
        let shares = SpeedRulerStudy.shares(numbers:numbers,comparable:Set(0..<13),matched:Set(0..<7))
        #expect(shares.map(\.total) == [3,10] && shares.map(\.matched) == [3,4])
        #expect(shares.filter(\.qualifies).map(\.prefix) == ["K"])
        let common = SpeedRulerStudy.shares(numbers:numbers,comparable:Set(0..<13),matched:Set(0..<12))
        #expect(common.filter(\.qualifies).map(\.prefix) == ["K","T"])
        var mixed = uniform(240,count:8)
        for i in 4..<8 { mixed[i] = sample(420) }
        let r = Fit.estimate([uniform(240),uniform(240),uniform(420),uniform(420),mixed],tolerance:20,cutoff:40,grid:.ten)
        #expect(r.count == 2 && r.allSatisfy { $0.members[4]?.count == 4 })
    }

    @MainActor @Test func samePrefixMultipleSetsAndRevision() throws {
        let stations = (0...6).map { Station(name:"站\($0)",kilometer:Double($0)*10) }
        let rail = Railway(name:"实测",stations:stations)
        let trains = (0..<6).map { i -> Train in
            let step = i < 3 ? 4 : 7
            let stops = stations.indices.map { j -> TimetableStop in
                let t = (1438 + j*step)%1440
                return .init(station:stations[j].name,arrival:t,departure:t)
            }
            return Train(number:"T\(i+1)",category:"任意",origin:"",destination:"",color:.blue,stops:stops)
        }
        let w = DiagramWorkspace(document:.init(title:"跨日",railways:[rail],pages:[],trains:trains))
        let s = SpeedRulerStudy.prepare(session:w.session,railwayID:rail.id,selected:Set(trains.map(\.id)))
        #expect(s.rulers.count == 2 && s.rulers.map { $0.seconds.values.min() } == [240,420])
        #expect(s.rulers.map(\.name) == ["T1","T2"])
        w.windowState.sidebarStudies[rail.id] = s
        #expect(w.diagramRenderer(scope:.fullPage,adaptiveTables:true).sidebarRulers[rail.id]?.id == s.rulers.first?.id)
        w.updateStation(at:1,kilometer:12)
        #expect(w.diagramRenderer(scope:.currentView,adaptiveTables:true).sidebarRulers.isEmpty)
    }
}
